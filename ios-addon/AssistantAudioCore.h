// Assistant audio: the decisions behind "Pause music for the assistant", as pure functions (no AVFoundation),
// so the host tests can run them. AssistantAudio.m applies them to the shared AVAudioSession on the phone.
//
// The stock answer player (-[RayNeoAudioPlayerAdapterImpl onCreate:]) sets PlayAndRecord with MixWithOthers,
// DefaultToSpeaker and AllowBluetoothA2DP (0x29) and never deactivates; in CarPlay that is assumed to put the car on
// its voice path for good (read from the RayNeo AI 1.0.21 binary). A glasses wake takes its microphone audio
// from the glasses, so the answer only needs Playback. With the setting on, an eligible answer plays under
// Playback with no options (not mixable, so other audio pauses) and the session is deactivated with
// NotifyOthersOnDeactivation when the turn ends, so other audio can resume.
#ifndef TIO_ASSISTANT_AUDIO_CORE_H
#define TIO_ASSISTANT_AUDIO_CORE_H
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// The session's category, as far as these rules care.
typedef enum {
    TIOAACategoryOther = 0,      // Ambient, SoloAmbient, anything else
    TIOAACategoryPlayback,
    TIOAACategoryPlayAndRecord,
    TIOAACategoryRecord,
    TIOAACategoryMultiRoute,
} TIOAACategory;

// AVAudioSessionCategoryOptions bits used here (AVFAudio AVAudioSessionTypes.h).
enum {
    TIOAAOptionMixWithOthers = 0x1,
    TIOAAOptionDefaultToSpeaker = 0x8,
    TIOAAOptionAllowBluetoothA2DP = 0x20,
    // What the stock answer player sets: MixWithOthers | DefaultToSpeaker | AllowBluetoothA2DP.
    TIOAAStockPlayerOptions = TIOAAOptionMixWithOthers | TIOAAOptionDefaultToSpeaker | TIOAAOptionAllowBluetoothA2DP,
};

typedef struct {
    TIOAACategory category;
    bool defaultMode;            // AVAudioSessionModeDefault
    unsigned long options;
} TIOAASession;

// Why an answer is or is not handled (the wire log records the reason).
typedef enum {
    TIOAAEligible = 0,
    TIOAAReasonOff,              // the setting is off: stock behaviour
    TIOAAReasonNoWake,           // no assistant wake in the last TIOAAWakeWindowSeconds
    TIOAAReasonCall,             // a phone call is active
    TIOAAReasonVolumeKeys,       // the teleprompter reads the volume keys through this session (RayNeo AI 1.0.37)
    TIOAAReasonSessionInUse,     // captions, a recorder, Agora or the phone-mic (mock/local) path holds the session
} TIOAAReason;

// The session is someone else's microphone setup: Record, MultiRoute, or PlayAndRecord in any shape other than the
// stock answer player's own (default mode, options exactly 0x29). Captions (Measurement mode, or our own with
// AllowBluetoothHFP), the phone-mic recorder (0x8) and voice chat modes all land here. A category such an owner left
// behind after it stopped also lands here: that answer then keeps stock behaviour (the conservative side).
bool TIOAASessionInUse(TIOAASession s);

// Whether an answer (the stock player's onCreate:, or our own spoken answer) gets the Playback handling.
// wakeRecent is ignored for our own speech (pass true). volumeKeys: the stock volume-key driver is on. The session's
// shape cannot tell that: it runs under Playback with MixWithOthers as well as under the stock player's 0x29.
TIOAAReason TIOAAEligibility(bool enabled, bool wakeRecent, bool callActive, bool volumeKeys, TIOAASession s);

// An assistant wake or player event in the last 180 s (refreshed by every turn event, so a multi-round dialog stays inside).
#define TIOAAWakeWindowSeconds 180.0
bool TIOAAWakeRecent(double now, double lastActivity);

// The session is still the one we set (Playback, default mode, no options), so deactivating it disturbs no one else.
bool TIOAAStillOurs(bool owned, TIOAASession s);

// The end of a turn. Events from the stock player, the AI listener and our own speech move the turn; each step says
// what to do with the pending release timer.
typedef enum {
    TIOAAEventWake = 0,          // onAudioRecordStart
    TIOAAEventCreate,            // player onCreate: (took = we set Playback for it)
    TIOAAEventStart,             // player onStart
    TIOAAEventSendFinish,        // player onSendFinish: no more audio will be queued
    TIOAAEventDrained,           // player handleBufferQueueDrained
    TIOAAEventDestroy,           // player onDestroy
    TIOAAEventComplete,          // onResponseComplete
    TIOAAEventSpeechBegin,       // our VoiceTTS starts speaking under our Playback session
    TIOAAEventSpeechEnd,         // our VoiceTTS finished, was interrupted or was cancelled
    TIOAAEventStall,             // the player went quiet for TIOAAWatchdogSeconds while we thought it played
} TIOAAEvent;

typedef enum {
    TIOAATimerKeep = 0,          // leave any pending timer as it is
    TIOAATimerCancel,            // cancel the pending timer
    TIOAATimerEnd,               // (re)arm the end-of-turn release, TIOAAEndSeconds
    TIOAATimerFallback,          // (re)arm the no-answer release, TIOAAFallbackSeconds
} TIOAATimer;

#define TIOAAEndSeconds 1.5
#define TIOAAFallbackSeconds 12.0

typedef struct {
    bool owned;                  // we set Playback for this turn and have not released it
    bool playing;                // the stock player is between onCreate:/onStart and its last drain or destroy
    bool sendFinished;           // onSendFinish came; the next drain is the last one
    bool complete;               // onResponseComplete came since the last wake
    bool speaking;               // our VoiceTTS is speaking under our session
} TIOAATurn;

TIOAATimer TIOAATurnStep(TIOAATurn *t, TIOAAEvent e, bool took);

// The stall guard. Whether every answer ends with onSendFinish and a last drain or a destroy is not established (an
// answer our VoiceTTS speaks may bring the player no audio at all), and a player we think plays blocks the release
// for good. So while we own the session and the player plays, the guard runs: 20 s after the player's last event
// (onCreate:, onStart, onPlayAudio:, onSendFinish, any drain) before onSendFinish, 180 s after it (the buffered rest
// of a long answer plays with no events). Then a Stall event ends the playing state. 0 = no guard.
#define TIOAAStallSeconds 20.0
#define TIOAAStallAfterSendFinishSeconds 180.0
double TIOAAWatchdogSeconds(const TIOAATurn *t);

// When the timer fires. Release = deactivate with NotifyOthersOnDeactivation; only when we own the session, nothing
// of ours is playing or speaking, no call is active and the session is still ours.
typedef enum {
    TIOAAFireNothing = 0,        // not ours, or something of ours is still playing: a later event arms again
    TIOAAFireRelease,            // deactivate now; ownership ends
    TIOAAFireDisown,             // someone else set the session since: leave it, ownership ends
    TIOAAFireRetry,              // a call is active: never deactivate during a call, try again in TIOAAFallbackSeconds
} TIOAAFire;
TIOAAFire TIOAAOnTimer(TIOAATurn *t, bool callActive, TIOAASession s);

// Whether the released session goes back to SoloAmbient (RayNeo AI 1.0.37: its volume-key driver gives up on the
// Playback with no options we would leave). s is read after the release: someone else's session stays as it is.
// playerQuiet: seconds since the stock player's last event. Less than the release delay means that the next answer is
// just taking the same shape on the player's thread; that answer's own release puts the session back.
bool TIOAARests(TIOAAFire f, double playerQuiet, TIOAASession s);

// Whether our own speech that found nowhere to play puts the session back as it found it (RayNeo AI 1.0.37, same reason).
// took: this attempt set our shape. An owned turn has its own release; playerQuiet and s as above.
bool TIOAAPutsBack(bool took, bool owned, double playerQuiet, TIOAASession s);

// Whether a session that refused our shape gets its own setup back: it kept PlayAndRecord but now has our options (none)
// in place of its own. Any other options are someone else's setup, made since.
bool TIOAARefusalPutsBack(TIOAASession before, TIOAASession refused);

const char *TIOAAReasonName(TIOAAReason r);
const char *TIOAAEventName(TIOAAEvent e);
const char *TIOAAFireName(TIOAAFire f);

#ifdef __cplusplus
}
#endif
#endif
