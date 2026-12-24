// "Pause music for the assistant" when iOS refuses our audio setup: AssistantAudio.m itself, on a stand-in audio session and a
// stand-in stock player. The stand-in refuses as iOS did with the app in the background: error 560557684, the category
// kept and its options cleared. The session must get its options back at once, by one more call and never a second, and an
// accepted setup must make the same calls as without any of this.
#import <AVFAudio/AVFAudio.h>
#import <CallKit/CallKit.h>
#import <objc/runtime.h>
#import "AssistantAudio.h"
#import "VoiceTTS.h"
#import "WireLog.h"

static int Failures;
#define CHECK(x) do { if(!(x)){Failures++;fprintf(stderr,"line %d: %s\n",__LINE__,#x);} } while(0)
#define CALLS(...) do { NSArray *want=@[__VA_ARGS__]; if(![Calls isEqual:want]){Failures++;fprintf(stderr,"line %d: calls %s, expected %s\n",__LINE__,Calls.description.UTF8String,want.description.UTF8String);} } while(0)

// ---- the wire log: the notes, as AssistantAudio.m hands them over ----
static NSMutableArray<NSDictionary *> *Refusals;
static NSMutableArray<NSString *> *Kinds;
static BOOL Rewritten;   // from the last note of a player made: its request became ours
BOOL TIOWireLogActive(void) {return YES;}
void TIOWireLogNativeNote(NSString *kind,NSDictionary *fields) {[Kinds addObject:kind];if([kind isEqual:@"session.refused"])[Refusals addObject:fields];if(fields[@"rewritten"])Rewritten=[fields[@"rewritten"] boolValue];}

// ---- the audio session ----
static NSMutableArray<NSString *> *Calls;     // every call that changes the session, as "category options answer"
static BOOL RefuseOurs,RefuseOthers;          // iOS says no to our Playback; to anything else
static NSInteger OptionsLeft;                 // the options a refused Playback leaves behind; -1: what was there
// The route: the car, which needs none of the options.
@interface StandInRoute : NSObject
@property(nonatomic,copy) NSArray *inputs,*outputs;
@property(nonatomic,copy) NSString *portType;
@end
@implementation StandInRoute
@end
static StandInRoute *Route;
@interface StandInSession : NSObject
@property(nonatomic,copy) NSString *category,*mode;
@property(nonatomic) AVAudioSessionCategoryOptions categoryOptions;
@end
@implementation StandInSession
- (id)currentRoute {return Route;}
- (BOOL)isOtherAudioPlaying {return NO;}
- (BOOL)secondaryAudioShouldBeSilencedHint {return NO;}
- (BOOL)take:(NSString *)category mode:(NSString *)mode options:(NSUInteger)options error:(NSError **)error {
    BOOL ours=[category isEqual:AVAudioSessionCategoryPlayback],refused=ours?RefuseOurs:RefuseOthers;
    [Calls addObject:[NSString stringWithFormat:@"%@ 0x%lx %@",[category stringByReplacingOccurrencesOfString:@"AVAudioSessionCategory" withString:@""],(unsigned long)options,refused?@"no":@"yes"]];
    if(refused){
        if(ours&&OptionsLeft>=0)self.categoryOptions=(NSUInteger)OptionsLeft;
        if(error)*error=[NSError errorWithDomain:NSOSStatusErrorDomain code:ours?560557684:-50 userInfo:nil];
        return NO;
    }
    self.category=category;if(mode)self.mode=mode;self.categoryOptions=options;
    return YES;
}
- (BOOL)setCategory:(NSString *)category mode:(NSString *)mode options:(NSUInteger)options error:(NSError **)error {return [self take:category mode:mode options:options error:error];}
- (BOOL)setCategory:(NSString *)category withOptions:(NSUInteger)options error:(NSError **)error {return [self take:category mode:nil options:options error:error];}
- (BOOL)setActive:(BOOL)active error:(NSError **)error {[Calls addObject:active?@"active":@"inactive"];return YES;}
- (BOOL)setActive:(BOOL)active withOptions:(NSUInteger)options error:(NSError **)error {return [self setActive:active error:error];}
@end
static StandInSession *Session;

// ---- the stock player: it asks for PlayAndRecord 0x29 unless PlayAndRecord is already set ----
static BOOL PlayerTold;static NSInteger PlayerError;
@interface RayNeoAudioPlayerAdapterImpl : NSObject
@end
@implementation RayNeoAudioPlayerAdapterImpl
- (BOOL)onCreate:(id)argument {
    if([Session.category isEqual:AVAudioSessionCategoryPlayAndRecord])return YES;
    NSError *error=nil;PlayerTold=[(id)Session setCategory:AVAudioSessionCategoryPlayAndRecord withOptions:0x29 error:&error];PlayerError=PlayerTold?0:error.code;
    return PlayerTold;
}
- (BOOL)onStart {return YES;}
- (BOOL)onPlayAudio:(id)data {return YES;}
- (BOOL)onSendFinish {return YES;}
- (void)handleBufferQueueDrained {}
- (BOOL)onDestroy {return YES;}
@end

// ---- RayNeo AI 1.0.37 with its volume keys, which are off ----
NSString *TIOHostProfile(void) {return @"ios1037";}
static void MakeVolumeKeys(void) {
    Class keys=objc_allocateClassPair(NSObject.class,"Runner.VolumeKeyInterceptor",0);
    class_addIvar(keys,"requestedByDart",1,0,"B");class_addIvar(keys,"hasListener",1,0,"B");
    class_addMethod(keys,NSSelectorFromString(@"onListenWithArguments:eventSink:"),imp_implementationWithBlock(^id(id me,id arguments,id sink){return nil;}),"@@:@@?");
    objc_registerClassPair(keys);
}

// ---- no phone call, and settings of this test program's own ----
@interface NoCalls : NSObject
@end
@implementation NoCalls
- (NSArray *)calls {return @[];}
- (void)setDelegate:(id)delegate queue:(dispatch_queue_t)queue {}
@end
static NSString *Suite(void) {return [NSString stringWithFormat:@"org.turboio.tests.assistant-audio.%d",getpid()];}
typedef __attribute__((ns_returns_retained)) id (*SuiteInit)(__attribute__((ns_consumed)) id,SEL,NSString *);
static SuiteInit StockInit;
static __attribute__((ns_returns_retained)) id OwnInit(__attribute__((ns_consumed)) id self,SEL cmd,NSString *suite) {return StockInit(self,cmd,Suite());}

static NSString *const PlayAndRecord=@"AVAudioSessionCategoryPlayAndRecord",*const Playback=@"AVAudioSessionCategoryPlayback",*const Ambient=@"AVAudioSessionCategoryAmbient";
// A session as found, and what iOS answers from now on.
static void Found(NSString *category,NSUInteger options,BOOL refuseOurs,BOOL refuseOthers,NSInteger left) {
    Session.category=category;Session.mode=AVAudioSessionModeDefault;Session.categoryOptions=options;
    RefuseOurs=refuseOurs;RefuseOthers=refuseOthers;OptionsLeft=left;PlayerTold=NO;PlayerError=0;
    [Calls removeAllObjects];[Refusals removeAllObjects];[Kinds removeAllObjects];
}
static BOOL Is(NSString *category,NSUInteger options) {return [Session.category isEqual:category]&&[Session.mode isEqual:AVAudioSessionModeDefault]&&Session.categoryOptions==options;}
static TIOAssistantSpeech Speak(void) {return TIOAssistantAudioSpeechBegin(^BOOL{return YES;});}
static BOOL Create(void) {TIOAssistantAudioWake();return [[RayNeoAudioPlayerAdapterImpl new] onCreate:nil];}
// The one note of a refusal: where, the three options, and the two error numbers. Numbers and a fixed word, nothing else.
static BOOL Noted(NSUInteger i,NSString *at,NSInteger before,NSInteger refused,NSInteger after,BOOL back,NSInteger backError) {
    if(i>=Refusals.count)return NO;
    NSMutableDictionary *got=[Refusals[i] mutableCopy];[got removeObjectsForKeys:@[@"session",@"turn",@"setting",@"call"]];   // what every note has
    return [got isEqual:@{@"at":at,@"optionsBefore":@(before),@"optionsRefused":@(refused),@"optionsPutBack":@(after),@"putBack":@(back),@"categoryError":@560557684,@"putBackError":@(backError)}];
}

static void Accepted(void) {
    Found(PlayAndRecord,0x29,NO,NO,0);
    CHECK(Speak()==TIOAssistantSpeechManaged&&Is(Playback,0));CALLS(@"Playback 0x0 yes",@"active");CHECK(!Refusals.count);
    TIOAssistantAudioSpeechEnd();
    Found(Ambient,0,NO,NO,0);   // the stock player's own call, rewritten
    CHECK(Create()&&PlayerTold&&Rewritten&&Is(Playback,0));CALLS(@"Playback 0x0 yes",@"active");CHECK(!Refusals.count);
    Found(PlayAndRecord,0x29,NO,NO,0);   // it makes no call
    CHECK(Create()&&Is(Playback,0));CALLS(@"Playback 0x0 yes",@"active");CHECK(!Refusals.count);
}
static void OwnSpeech(void) {
    Found(PlayAndRecord,0x29,YES,NO,0);
    CHECK(Speak()==TIOAssistantSpeechRefused);CHECK(Is(PlayAndRecord,0x29));
    CALLS(@"Playback 0x0 no",@"PlayAndRecord 0x29 yes");CHECK(Refusals.count==1&&Noted(0,@"speech",0x29,0,0x29,YES,0));
    // The next answer is not taken for someone else's microphone: refused again, it is put back again; accepted, it is ours.
    CHECK(Speak()==TIOAssistantSpeechRefused&&Is(PlayAndRecord,0x29));CHECK(Calls.count==4);
    RefuseOurs=NO;CHECK(Speak()==TIOAssistantSpeechManaged&&Is(Playback,0));TIOAssistantAudioSpeechEnd();
}
static void PutBackRefusedToo(void) {
    Found(PlayAndRecord,0x29,YES,YES,0);
    CHECK(Speak()==TIOAssistantSpeechRefused&&Is(PlayAndRecord,0));   // as the refusal left it
    CALLS(@"Playback 0x0 no",@"PlayAndRecord 0x29 no");CHECK(Refusals.count==1&&Noted(0,@"speech",0x29,0,0,NO,-50));
    CHECK(Speak()==TIOAssistantSpeechUnmanaged);CHECK(Calls.count==2);   // now it counts as in use: nothing is tried
    Found(PlayAndRecord,0x29,YES,YES,0);
    CHECK(Create()&&Is(PlayAndRecord,0));CALLS(@"Playback 0x0 no",@"PlayAndRecord 0x29 no");
    Found(Ambient,0,YES,YES,0);   // the player hears the answer to its own request
    CHECK(!Create()&&PlayerError==-50&&Is(Ambient,0));CALLS(@"Playback 0x0 no",@"PlayAndRecord 0x29 no",@"Playback 0x0 no");
    NSUInteger calls=Calls.count;[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:3.5]];CHECK(Calls.count==calls);   // nor later, past the 3 s put-back
}
static void NothingToPutBack(void) {
    Found(PlayAndRecord,0x29,YES,NO,-1);   // the refusal left the options alone
    CHECK(Speak()==TIOAssistantSpeechRefused&&Is(PlayAndRecord,0x29));CALLS(@"Playback 0x0 no");CHECK(Refusals.count==1&&Noted(0,@"speech",0x29,0x29,0x29,NO,0));
    Found(PlayAndRecord,0x29,YES,NO,0x4);   // our captions took the session at that moment
    CHECK(Speak()==TIOAssistantSpeechRefused&&Is(PlayAndRecord,0x4));CALLS(@"Playback 0x0 no");
    Found(Ambient,0,YES,NO,0);
    CHECK(Speak()==TIOAssistantSpeechRefused&&Is(Ambient,0));CALLS(@"Playback 0x0 no");
}
static void StockPlayer(void) {
    Found(PlayAndRecord,0x29,YES,NO,0);   // the player makes no call; ours after it is refused
    CHECK(Create()&&Is(PlayAndRecord,0x29));CALLS(@"Playback 0x0 no",@"PlayAndRecord 0x29 yes");CHECK(Refusals.count==1&&Noted(0,@"player.create",0x29,0,0x29,YES,0));
    Found(Ambient,0,YES,NO,0);   // the player's own request is made after all
    CHECK(Create()&&PlayerTold&&!Rewritten&&Is(PlayAndRecord,0x29));
    CALLS(@"Playback 0x0 no",@"PlayAndRecord 0x29 yes",@"Playback 0x0 no",@"PlayAndRecord 0x29 yes");
    CHECK(Refusals.count==2&&Noted(0,@"player.category",0,0,0x29,YES,0)&&Noted(1,@"player.create",0x29,0,0x29,YES,0));
    RefuseOurs=NO;CHECK(Speak()==TIOAssistantSpeechManaged&&Is(Playback,0));TIOAssistantAudioSpeechEnd();
}
// An answer that VoiceTTS speaks piece by piece, as its text arrives.
static NSString *Text;
static void Piece(TIOVoiceTTS *voice,NSString *sentence,BOOL last) {Text=[Text stringByAppendingString:sentence];[voice appendFullText:Text finished:last];}
static void Pieces(TIOVoiceTTS *voice) {
    [voice beginTurn];Text=@"";
    Piece(voice,@"This is the first sentence. ",NO);Piece(voice,@"This is the second sentence. ",NO);Piece(voice,@"This is the third sentence. ",YES);
}
static void StreamedAnswer(void) {
    TIOVoiceTTS *voice=[TIOVoiceTTS new];
    Found(PlayAndRecord,0x29,YES,NO,0);   // refused: tried and put back before the first piece, then left alone while the answer is spoken
    Pieces(voice);CALLS(@"Playback 0x0 no",@"PlayAndRecord 0x29 yes",@"active",@"speak",@"active",@"speak",@"active",@"speak");CHECK(Is(PlayAndRecord,0x29)&&Refusals.count==1);
    [Calls removeAllObjects];   // the next answer asks again
    Pieces(voice);CALLS(@"Playback 0x0 no",@"PlayAndRecord 0x29 yes",@"active",@"speak",@"active",@"speak",@"active",@"speak");CHECK(Is(PlayAndRecord,0x29)&&Refusals.count==2);
    [Calls removeAllObjects];RefuseOurs=NO;
    Pieces(voice);CALLS(@"Playback 0x0 yes",@"active",@"speak",@"speak",@"speak");CHECK(Is(Playback,0));
    [voice cancel];
    Found(PlayAndRecord,0x4,NO,NO,0);   // not refused but held by our captions: the piece after them still gets our setup
    [voice beginTurn];Text=@"";Piece(voice,@"This is the first sentence. ",NO);CALLS(@"active",@"speak");
    Session.categoryOptions=0x29;Piece(voice,@"This is the second sentence. ",YES);CALLS(@"active",@"speak",@"Playback 0x0 yes",@"active",@"speak");
    [voice cancel];
}

int main(void) {
    @autoreleasepool {
        Calls=[NSMutableArray new];Refusals=[NSMutableArray new];Kinds=[NSMutableArray new];Session=[StandInSession new];
        Session.category=Ambient;Session.mode=AVAudioSessionModeDefault;
        Method init=class_getInstanceMethod(NSUserDefaults.class,@selector(initWithSuiteName:));StockInit=(SuiteInit)method_getImplementation(init);method_setImplementation(init,(IMP)OwnInit);
        method_setImplementation(class_getClassMethod(AVAudioSession.class,@selector(sharedInstance)),imp_implementationWithBlock(^id(id c){return Session;}));
        class_replaceMethod(object_getClass(CXCallObserver.class),@selector(new),imp_implementationWithBlock(^id __attribute__((ns_returns_retained)) (id c){return [NoCalls new];}),"@@:");
        Route=[StandInRoute new];Route.portType=AVAudioSessionPortCarAudio;Route.inputs=@[];Route.outputs=@[Route];
        method_setImplementation(class_getInstanceMethod(AVSpeechSynthesizer.class,@selector(speakUtterance:)),imp_implementationWithBlock(^(id me,AVSpeechUtterance *utterance){[Calls addObject:@"speak"];}));
        MakeVolumeKeys();CHECK(TIOAssistantAudioInstall());CHECK((id)AVAudioSession.sharedInstance==Session&&TIOAssistantAudioPausesMusic());
        if(!Failures){Accepted();OwnSpeech();StockPlayer();NothingToPutBack();StreamedAnswer();PutBackRefusedToo();}
        [[NSUserDefaults new] removePersistentDomainForName:Suite()];
        if(Failures){fprintf(stderr,"%d checks failed (%s)\n",Failures,TIOAssistantAudioInstallState().UTF8String);return 1;}
        printf("PASS assistant audio session: a refused setup is put back once and not asked for again in the same answer, an accepted one makes the same calls\n");
    }
    return 0;
}
