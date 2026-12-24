#import <Foundation/Foundation.h>
#import "AssistantAudioCore.h"

// "Pause music for the assistant" (AssistantAudioCore.h has the rules). The setting lives in the addon's preferences
// suite (io.turboio.official-private-addon) under this key; unset means on.
FOUNDATION_EXPORT NSString *const TIOAssistantAudioPrefKey;
FOUNDATION_EXPORT BOOL TIOAssistantAudioPausesMusic(void);
FOUNDATION_EXPORT void TIOAssistantAudioSetPausesMusic(BOOL on);

// Hooks the stock answer player (RayNeoAudioPlayerAdapterImpl onCreate:, onStart, onPlayAudio:, onSendFinish,
// handleBufferQueueDrained, onDestroy) and AVAudioSession -setCategory:withOptions:error: (a pass-through outside
// the player's onCreate:); on RayNeo AI 1.0.37 also the volume keys' onListenWithArguments:eventSink:. All or nothing:
// any class or signature that differs leaves everything stock. Call once, on the main queue, after the AI listener
// hooks (onAudioRecordStart, onResponseComplete) are installed.
FOUNDATION_EXPORT BOOL TIOAssistantAudioInstall(void);
// "installed", "not installed: <reason>", or "not called" (for the load report).
FOUNDATION_EXPORT NSString *TIOAssistantAudioInstallState(void);

// From the AI listener hooks, any thread: onAudioRecordStart and onResponseComplete.
FOUNDATION_EXPORT void TIOAssistantAudioWake(void);
FOUNDATION_EXPORT void TIOAssistantAudioResponseComplete(void);

// Our own spoken answers (VoiceTTS, main queue).
typedef NS_ENUM(NSInteger, TIOAssistantSpeech) {
    TIOAssistantSpeechUnmanaged = 0, // the setting is off, a call is active, the volume keys are on or the session is
                                     // someone else's: the caller activates the session as before
    TIOAssistantSpeechNoAudio,       // Playback set, but routeOK said no or activation failed: nothing plays (1.0.37:
                                     // the session is put back as it was 3 s later, unless an answer has it)
    TIOAssistantSpeechManaged,       // Playback set and active; call TIOAssistantAudioSpeechEnd when speech ends
    TIOAssistantSpeechRefused,       // iOS refused Playback; the session has its own setup back where the refusal
                                     // took it. As Unmanaged, but the caller does not ask again for the same answer:
                                     // each try could take the headphones away for a moment, under the speech
};
// Sets Playback with no options, then asks routeOK (the route is read after the category is set), then activates.
FOUNDATION_EXPORT TIOAssistantSpeech TIOAssistantAudioSpeechBegin(BOOL (^routeOK)(void));
FOUNDATION_EXPORT void TIOAssistantAudioSpeechEnd(void);
