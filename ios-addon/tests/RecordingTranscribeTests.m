// Transcribe on device without the speech pack: the real transcriber on made-up recordings, with Apple's recogniser and the
// speech pack stubbed. Each second of a recording holds one level: silence, English, Chinese, or a level on which the recogniser fails.
#undef NDEBUG
#import <Foundation/Foundation.h>
#import <Speech/Speech.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#include <assert.h>
#include <math.h>
static NSMutableArray<NSString *> *Asked;static void (^OnAsk)(NSUInteger count);
@interface FakeResult:NSObject
@property(nonatomic) NSString *formattedString;
@end
@implementation FakeResult
- (BOOL)isFinal{return YES;}
- (id)bestTranscription{return self;}
@end
@interface FakeRequest:NSObject
@property(nonatomic) BOOL requiresOnDeviceRecognition,shouldReportPartialResults,addsPunctuation;
@property(nonatomic,copy) void (^handler)(id,NSError *);
@property(nonatomic) int heard;@property(nonatomic) BOOL fails;
@end
@implementation FakeRequest
- (void)appendAudioPCMBuffer:(AVAudioPCMBuffer *)b{for(AVAudioFrameCount i=0;i<b.frameLength;i++){int level=(int)lroundf(b.floatChannelData[0][i]*8);if(level==3)self.fails=YES;else if(level&&!self.heard)self.heard=level;}}
- (void)endAudio{
    if(self.fails){self.handler(nil,[NSError errorWithDomain:@"kAFAssistantErrorDomain" code:203 userInfo:nil]);return;}
    if(!self.heard){self.handler(nil,[NSError errorWithDomain:@"kAFAssistantErrorDomain" code:1110 userInfo:nil]);return;}
    FakeResult *result=[FakeResult new];result.formattedString=self.heard==2?@"你好":@"hello";self.handler(result,nil);
}
@end
@interface FakeTask:NSObject
- (void)cancel;
@end
@implementation FakeTask
- (void)cancel{}
@end
@interface FakeRecognizer:NSObject
@property(nonatomic) NSString *locale;@property(nonatomic) NSOperationQueue *queue;
@end
@implementation FakeRecognizer
+ (void)requestAuthorization:(void(^)(SFSpeechRecognizerAuthorizationStatus))done{done(SFSpeechRecognizerAuthorizationStatusAuthorized);}
- (instancetype)initWithLocale:(NSLocale *)locale{if((self=[super init]))_locale=locale.localeIdentifier;return self;}
- (BOOL)supportsOnDeviceRecognition{return YES;}
- (id)recognitionTaskWithRequest:(FakeRequest *)request resultHandler:(void(^)(id,NSError *))handler{request.handler=handler;[Asked addObject:self.locale];if(OnAsk)OnAsk(Asked.count);return [FakeTask new];}
@end
#define SFSpeechRecognizer FakeRecognizer
#define SFSpeechAudioBufferRecognitionRequest FakeRequest
#define SFSpeechRecognitionTask FakeTask
#include "../RecordingTranscribe.m"
#undef SFSpeechRecognizer
#undef SFSpeechAudioBufferRecognitionRequest
#undef SFSpeechRecognitionTask
static NSString *Pack;   // what the installed speech pack answers; nil = not installed
BOOL TIOAppleAILoaded(void){return YES;}
void TIOAppleSpeechStatus(NSString *locale,void(^done)(NSDictionary *)){done(@{@"installed":@(Pack!=nil)});}
id TIOAppleSpeechTranscribe(NSURL *file,NSString *locale,void(^progress)(double),void(^done)(NSString *,NSString *)){done(Pack,nil);return NSObject.new;}
static NSString *Folder;static int Copies;
NSURL *TIOAudioShareCopy(NSURL *home,NSURL *source,NSError **error){
    NSString *dir=[Folder stringByAppendingPathComponent:[NSString stringWithFormat:@"copy%d",Copies++]];[NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *copy=[NSURL fileURLWithPath:[dir stringByAppendingPathComponent:source.lastPathComponent]];assert([NSFileManager.defaultManager copyItemAtURL:source toURL:copy error:error]);return copy;
}
// A file that says it is longer than it is.
static AVAudioFramePosition Extra;static AVAudioFramePosition (*RealLength)(id,SEL);
static AVAudioFramePosition Longer(id self,SEL cmd){return RealLength(self,cmd)+Extra;}
/* parts: seconds and level by turns. */
static NSURL *Recording(NSArray<NSNumber *> *parts){
    const int rate=8000;NSURL *url=[NSURL fileURLWithPath:[Folder stringByAppendingPathComponent:@"recording.wav"]];[NSFileManager.defaultManager removeItemAtURL:url error:nil];
    @autoreleasepool{
        AVAudioFormat *format=[[AVAudioFormat alloc]initStandardFormatWithSampleRate:rate channels:1];
        AVAudioFile *file=[[AVAudioFile alloc]initForWriting:url settings:@{AVFormatIDKey:@(kAudioFormatLinearPCM),AVSampleRateKey:@(rate),AVNumberOfChannelsKey:@1,AVLinearPCMBitDepthKey:@16,AVLinearPCMIsFloatKey:@NO} error:nil];assert(file);
        for(NSUInteger p=0;p+1<parts.count;p+=2)for(int s=0;s<parts[p].intValue;s++){AVAudioPCMBuffer *b=[[AVAudioPCMBuffer alloc]initWithPCMFormat:format frameCapacity:rate];b.frameLength=rate;for(int i=0;i<rate;i++)b.floatChannelData[0][i]=parts[p+1].intValue/8.f;assert([file writeFromBuffer:b error:nil]);}
    }
    return url;
}
static NSString *Text,*Fault;
static void Run(NSString *language,NSArray<NSNumber *> *parts){
    TIORecordingTranscriber *t=[TIORecordingTranscriber new];Asked=[NSMutableArray new];Text=Fault=nil;__block BOOL done=NO;
    if(OnAsk){void (^hook)(NSUInteger)=OnAsk;OnAsk=^(NSUInteger n){hook(n);if(n==2)[t cancel];};}
    [t transcribeFile:Recording(parts) language:language progress:^(NSString *stage,double f){} completion:^(NSString *markdown,NSString *error){Text=markdown;Fault=error;done=YES;}];
    NSDate *end=[NSDate dateWithTimeIntervalSinceNow:60];
    while(!done&&end.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    if(!done){fprintf(stderr,"no end after 60 s, %lu pieces asked\n",(unsigned long)Asked.count);abort();}
    assert(!Text!=!Fault);OnAsk=nil;   // a transcript or a reason, never both or neither
}
static void Is(NSString *got,NSString *want){if(got!=want&&![got isEqual:want]){fprintf(stderr,"got: %s\nwanted: %s\n",(got?:Fault).UTF8String,want.UTF8String);abort();}}
int main(void){@autoreleasepool{
    TAISetUILanguage(@"en");
    Folder=[NSHomeDirectory() stringByAppendingPathComponent:@"transcribe"];[NSFileManager.defaultManager createDirectoryAtPath:Folder withIntermediateDirectories:YES attributes:nil error:nil];
    // Pieces of 50 s. A silent piece, first, in the middle or last, is empty text.
    Run(@"en",@[@50,@1,@50,@0,@50,@1,@3,@0]);Is(Text,@"[00:00] hello\n[01:40] hello");
    Run(@"zh",@[@50,@0,@10,@2]);Is(Text,@"[00:50] 你好");assert([[NSSet setWithArray:Asked] isEqual:[NSSet setWithObject:@"zh-CN"]]);
    // Nothing but silence: said so.
    Run(@"en",@[@120,@0]);Is(Fault,@"No speech was found in this recording.");
    // Another failure after some text keeps the text and names the place; before any text it is the failure, also after silence.
    Run(@"en",@[@50,@1,@50,@0,@5,@3,@95,@1]);Is(Text,@"[00:00] hello\n[01:40] Transcription stopped here. The rest of the recording is missing.");assert(Asked.count==3);
    Run(@"en",@[@50,@3,@50,@1]);Is(Fault,TIOAppleErrorMessage(@"other"));
    Run(@"en",@[@50,@0,@50,@3,@50,@1]);Is(Fault,TIOAppleErrorMessage(@"other"));
    // Cancelled in the second piece: no half transcript.
    OnAsk=^(NSUInteger n){};Run(@"en",@[@150,@1]);Is(Fault,TIOAppleErrorMessage(@"cancelled"));assert(Asked.count==2);
    // Auto: the language comes from the first 30 s stretch with speech, and the transcript still starts at the beginning.
    Run(@"auto",@[@70,@0,@50,@2]);Is(Text,@"[00:50] 你好\n[01:40] 你好");assert(Asked.count==6&&[Asked.lastObject isEqual:@"zh-CN"]);
    Run(@"auto",@[@70,@0,@50,@1]);Is(Text,@"[00:50] hello\n[01:40] hello");assert([Asked.lastObject isEqual:@"en-US"]);
    // It gives up after ten stretches: 5 minutes of silence, then 8 pieces in English.
    Run(@"auto",@[@400,@0]);Is(Fault,@"No speech was found in this recording.");assert(Asked.count==18&&[Asked[9] isEqual:@"zh-CN"]&&[Asked[10] isEqual:@"en-US"]);
    // A file that ends before its stated length ends the transcript.
    Method m=class_getInstanceMethod(AVAudioFile.class,@selector(length));RealLength=(void *)method_setImplementation(m,(IMP)Longer);Extra=8000*20;
    Run(@"en",@[@55,@1]);Is(Text,@"[00:00] hello\n[00:50] hello");Extra=0;
    // The installed speech pack answers for the whole file; its empty answer is no speech too.
    Pack=@"[00:03] hi";Run(@"en",@[@5,@1]);Is(Text,@"[00:03] hi");assert(!Asked.count);
    Pack=@"";Run(@"en",@[@5,@0]);Is(Fault,@"No speech was found in this recording.");Pack=nil;
    assert(![NSFileManager.defaultManager fileExistsAtPath:[Folder stringByAppendingPathComponent:@"copy0"]]);
    puts("recording-transcribe: PASS");
}return 0;}
