// "Pause music for the assistant": the pure rules in AssistantAudioCore.c (no AVFoundation, no device).
// Eligibility, the "someone else's microphone" rule, the wake window, the still-ours check, and the end of a turn
// through the stock player's, the AI listener's and our own speech events.
#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "AssistantAudioCore.h"

static TIOAASession S(TIOAACategory c, bool defaultMode, unsigned long options) {return (TIOAASession){c,defaultMode,options};}
static const TIOAASession Ours = {TIOAACategoryPlayback, true, 0};
static const TIOAASession StockPlayer = {TIOAACategoryPlayAndRecord, true, 0x29};

static void Rules(void) {
    // The stock player's options are MixWithOthers | DefaultToSpeaker | AllowBluetoothA2DP.
    assert(TIOAAStockPlayerOptions == 0x29);

    // Someone else's microphone: Record, MultiRoute, and PlayAndRecord in any shape but the stock player's.
    assert(TIOAASessionInUse(S(TIOAACategoryRecord, true, 0)));
    assert(TIOAASessionInUse(S(TIOAACategoryMultiRoute, true, 0)));
    assert(TIOAASessionInUse(S(TIOAACategoryPlayAndRecord, true, 0x8)));          // phone-mic recorder (mock/local), H7
    assert(TIOAASessionInUse(S(TIOAACategoryPlayAndRecord, false, 0x8)));         // stock captions, Measurement mode, H5
    assert(TIOAASessionInUse(S(TIOAACategoryPlayAndRecord, true, 0x4)));          // our captions, AllowBluetoothHFP, A3
    assert(TIOAASessionInUse(S(TIOAACategoryPlayAndRecord, false, 0x29)));        // the player's options in a voice mode
    assert(TIOAASessionInUse(S(TIOAACategoryPlayAndRecord, true, 0x29 | 0x4)));
    assert(!TIOAASessionInUse(StockPlayer));                                      // left behind by an earlier stock answer
    assert(!TIOAASessionInUse(Ours));
    assert(!TIOAASessionInUse(S(TIOAACategoryPlayback, true, 0x9)));              // OfflineTTSWrapper, H8
    assert(!TIOAASessionInUse(S(TIOAACategoryOther, true, 0x1)));                 // Ambient from the volume-key driver, H1

    // Eligibility: the setting first, then a call, then the session, then the wake window.
    assert(TIOAAEligibility(false, true, true, false, S(TIOAACategoryRecord, true, 0)) == TIOAAReasonOff);
    assert(TIOAAEligibility(true, true, true, false, StockPlayer) == TIOAAReasonCall);
    assert(TIOAAEligibility(true, false, false, false, S(TIOAACategoryPlayAndRecord, true, 0x8)) == TIOAAReasonSessionInUse);
    assert(TIOAAEligibility(true, false, false, false, StockPlayer) == TIOAAReasonNoWake);
    assert(TIOAAEligibility(true, true, false, false, StockPlayer) == TIOAAEligible);
    assert(TIOAAEligibility(true, true, false, false, Ours) == TIOAAEligible);
    assert(TIOAAEligibility(true, true, false, false, S(TIOAACategoryOther, true, 1)) == TIOAAEligible);

    // The teleprompter's volume keys are on (RayNeo AI 1.0.37): no session is taken, whatever its shape. The driver runs
    // under Playback with MixWithOthers, and after one stock answer under the player's own 0x29.
    const TIOAASession driver = S(TIOAACategoryPlayback, true, 0x1);
    assert(TIOAAEligibility(true, true, false, true, driver) == TIOAAReasonVolumeKeys && TIOAAEligibility(true, true, false, true, StockPlayer) == TIOAAReasonVolumeKeys);
    assert(TIOAAEligibility(true, true, false, false, driver) == TIOAAEligible && TIOAAEligibility(false, true, false, true, driver) == TIOAAReasonOff);
    assert(!strcmp(TIOAAReasonName(TIOAAReasonVolumeKeys), "volumeKeys"));

    // After a release the session goes back to SoloAmbient only if it still has our shape, and not while the next answer
    // is taking it. No other outcome of the timer touches it.
    assert(TIOAARests(TIOAAFireRelease, TIOAAEndSeconds, Ours) && TIOAARests(TIOAAFireRelease, 600, Ours));
    assert(!TIOAARests(TIOAAFireRelease, 0.1, Ours));
    assert(!TIOAARests(TIOAAFireRelease, 600, driver) && !TIOAARests(TIOAAFireRelease, 600, StockPlayer) && !TIOAARests(TIOAAFireRelease, 600, S(TIOAACategoryPlayAndRecord, true, 0x4)));
    assert(!TIOAARests(TIOAAFireNothing, 600, Ours) && !TIOAARests(TIOAAFireDisown, 600, Ours) && !TIOAARests(TIOAAFireRetry, 600, Ours));

    // Our own speech found nowhere to play: only the attempt that set our shape puts the session back, and not under an
    // answer that owns it or is just taking it.
    assert(TIOAAPutsBack(true, false, TIOAAEndSeconds, Ours) && TIOAAPutsBack(true, false, 600, Ours));
    assert(!TIOAAPutsBack(false, false, 600, Ours) && !TIOAAPutsBack(true, true, 600, Ours) && !TIOAAPutsBack(true, false, 0.1, Ours));
    assert(!TIOAAPutsBack(true, false, 600, driver) && !TIOAAPutsBack(true, false, 600, StockPlayer));

    // iOS refused our shape and cleared the options of the PlayAndRecord it kept: put back. Not when it took nothing, when
    // there was nothing to take, or when what is there now is someone else's.
    const TIOAASession cleared = S(TIOAACategoryPlayAndRecord, true, 0);
    assert(TIOAASessionInUse(cleared) && TIOAARefusalPutsBack(StockPlayer, cleared));
    assert(!TIOAARefusalPutsBack(StockPlayer, StockPlayer) && !TIOAARefusalPutsBack(cleared, cleared));
    assert(!TIOAARefusalPutsBack(StockPlayer, S(TIOAACategoryPlayAndRecord, true, 0x4)) && !TIOAARefusalPutsBack(StockPlayer, S(TIOAACategoryPlayAndRecord, false, 0)));
    assert(!TIOAARefusalPutsBack(StockPlayer, S(TIOAACategoryRecord, true, 0)) && !TIOAARefusalPutsBack(driver, S(TIOAACategoryPlayback, true, 0)));

    // The wake window: 180 s from the last activity; never before any, never for a clock that went back.
    assert(!TIOAAWakeRecent(100, 0));
    assert(TIOAAWakeRecent(1000, 1000));
    assert(TIOAAWakeRecent(1179.9, 1000));
    assert(!TIOAAWakeRecent(1180, 1000));
    assert(!TIOAAWakeRecent(999, 1000));

    // Still ours: owned, and exactly Playback, default mode, no options.
    assert(TIOAAStillOurs(true, Ours));
    assert(!TIOAAStillOurs(false, Ours));
    assert(!TIOAAStillOurs(true, StockPlayer));
    assert(!TIOAAStillOurs(true, S(TIOAACategoryPlayback, false, 0)));
    assert(!TIOAAStillOurs(true, S(TIOAACategoryPlayback, true, 0x1)));
    assert(!TIOAAStillOurs(true, S(TIOAACategoryPlayAndRecord, true, 0x4)));

    assert(!strcmp(TIOAAReasonName(TIOAAReasonSessionInUse), "sessionInUse") && !strcmp(TIOAAEventName(TIOAAEventDrained), "player.drained"));
    assert(!strcmp(TIOAAFireName(TIOAAFireRelease), "release") && !strcmp(TIOAAEventName(TIOAAEventStall), "player.stall"));
}

#define STEP(t, e, took, want) do { TIOAATimer got = TIOAATurnStep(&(t), (e), (took)); \
    if (got != (want)) { fprintf(stderr, "line %d: %s gave %d, expected %d\n", __LINE__, TIOAAEventName(e), got, (want)); assert(0); } } while (0)

static void Turns(void) {
    // One answer: wake, the player plays, onSendFinish, the response completes while audio still plays, the last
    // drain arms the short release, and the timer deactivates.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventWake, false, TIOAATimerCancel);
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel); assert(t.owned && t.playing);
     STEP(t, TIOAAEventStart, false, TIOAATimerCancel);
     STEP(t, TIOAAEventDrained, false, TIOAATimerKeep); assert(t.playing);           // a gap between chunks
     STEP(t, TIOAAEventSendFinish, false, TIOAATimerKeep);
     STEP(t, TIOAAEventComplete, false, TIOAATimerKeep);                             // still playing
     STEP(t, TIOAAEventDrained, false, TIOAATimerEnd); assert(!t.playing && !t.sendFinished);
     assert(TIOAAOnTimer(&t, false, Ours) == TIOAAFireRelease && !t.owned);
     assert(TIOAAOnTimer(&t, false, Ours) == TIOAAFireNothing);}                     // released once

    // The last drain before the response completes: the long release first, the short one at completion.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel);
     STEP(t, TIOAAEventSendFinish, false, TIOAATimerKeep);
     STEP(t, TIOAAEventDrained, false, TIOAATimerFallback);
     STEP(t, TIOAAEventComplete, false, TIOAATimerEnd);}

    // A dialog: the next wake turns the pending release into the long one, the next answer cancels it.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventWake, false, TIOAATimerCancel);
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel);
     STEP(t, TIOAAEventSendFinish, false, TIOAATimerKeep);
     STEP(t, TIOAAEventComplete, false, TIOAATimerKeep);
     STEP(t, TIOAAEventDrained, false, TIOAATimerEnd);
     STEP(t, TIOAAEventWake, false, TIOAATimerFallback); assert(!t.complete && t.owned);
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel);
     STEP(t, TIOAAEventComplete, false, TIOAATimerKeep);
     STEP(t, TIOAAEventSendFinish, false, TIOAATimerKeep);
     STEP(t, TIOAAEventDrained, false, TIOAATimerEnd);}

    // A wake while the answer plays (barge-in): nothing pending; the player's destroy arms the long release.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel);
     STEP(t, TIOAAEventComplete, false, TIOAATimerKeep);
     STEP(t, TIOAAEventWake, false, TIOAATimerCancel); assert(!t.complete);
     STEP(t, TIOAAEventDestroy, false, TIOAATimerFallback);
     STEP(t, TIOAAEventComplete, false, TIOAATimerEnd);}

    // An answer we did not take (stock behaviour): nothing is ever armed or released.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventWake, false, TIOAATimerCancel);
     STEP(t, TIOAAEventCreate, false, TIOAATimerCancel); assert(!t.owned);
     STEP(t, TIOAAEventSendFinish, false, TIOAATimerKeep);
     STEP(t, TIOAAEventDrained, false, TIOAATimerKeep);
     STEP(t, TIOAAEventComplete, false, TIOAATimerKeep);
     assert(TIOAAOnTimer(&t, false, StockPlayer) == TIOAAFireNothing);}

    // A later answer we cannot take (a call started, captions took the session) ends our ownership.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel);
     STEP(t, TIOAAEventCreate, false, TIOAATimerCancel); assert(!t.owned);}

    // Our own speech: begin owns, end arms the short release unless the player still plays.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventSpeechBegin, true, TIOAATimerCancel); assert(t.owned && t.speaking);
     assert(TIOAAOnTimer(&t, false, Ours) == TIOAAFireNothing && t.owned);           // never while speaking
     STEP(t, TIOAAEventSpeechEnd, false, TIOAATimerEnd);
     assert(TIOAAOnTimer(&t, false, Ours) == TIOAAFireRelease);}
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel);
     STEP(t, TIOAAEventSpeechBegin, true, TIOAATimerCancel);
     STEP(t, TIOAAEventComplete, false, TIOAATimerKeep);
     STEP(t, TIOAAEventSendFinish, false, TIOAATimerKeep);
     STEP(t, TIOAAEventDrained, false, TIOAATimerKeep);                              // our speech still runs
     STEP(t, TIOAAEventSpeechEnd, false, TIOAATimerEnd);}
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel);
     STEP(t, TIOAAEventSpeechBegin, true, TIOAATimerCancel);
     STEP(t, TIOAAEventSpeechEnd, false, TIOAATimerKeep);}                           // the player still plays
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventSpeechEnd, false, TIOAATimerKeep); assert(!t.owned);}         // an end without a begin

    // The timer: someone else set the session since (captions): leave it alone and stop owning it.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventSpeechBegin, true, TIOAATimerCancel);
     STEP(t, TIOAAEventSpeechEnd, false, TIOAATimerEnd);
     assert(TIOAAOnTimer(&t, false, S(TIOAACategoryPlayAndRecord, true, 0x4)) == TIOAAFireDisown && !t.owned);}
    // A call: never deactivate during it; retry, then release once it is over.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventSpeechBegin, true, TIOAATimerCancel);
     STEP(t, TIOAAEventSpeechEnd, false, TIOAATimerEnd);
     assert(TIOAAOnTimer(&t, true, Ours) == TIOAAFireRetry && t.owned);
     assert(TIOAAOnTimer(&t, false, Ours) == TIOAAFireRelease && !t.owned);}
    // The stall guard: 20 s before onSendFinish, 180 s after it, none when we do not own the session or nothing plays.
    {TIOAATurn t = {0};
     assert(TIOAAWatchdogSeconds(&t) == 0);
     STEP(t, TIOAAEventCreate, false, TIOAATimerCancel); assert(TIOAAWatchdogSeconds(&t) == 0);     // not ours
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel); assert(TIOAAWatchdogSeconds(&t) == TIOAAStallSeconds);
     STEP(t, TIOAAEventSendFinish, false, TIOAATimerKeep); assert(TIOAAWatchdogSeconds(&t) == TIOAAStallAfterSendFinishSeconds);
     STEP(t, TIOAAEventDrained, false, TIOAATimerFallback); assert(TIOAAWatchdogSeconds(&t) == 0);}
    // A player that never reports its end (our speech said the answer, the player got no audio): the stall ends it.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventWake, false, TIOAATimerCancel);
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel);
     STEP(t, TIOAAEventSpeechBegin, true, TIOAATimerCancel);
     STEP(t, TIOAAEventComplete, false, TIOAATimerKeep);
     STEP(t, TIOAAEventSpeechEnd, false, TIOAATimerKeep);                            // the player "still plays"
     STEP(t, TIOAAEventStall, false, TIOAATimerEnd); assert(!t.playing && !t.sendFinished);
     STEP(t, TIOAAEventStall, false, TIOAATimerKeep);                                // nothing plays: no effect
     assert(TIOAAOnTimer(&t, false, Ours) == TIOAAFireRelease);}
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel);
     STEP(t, TIOAAEventSpeechBegin, true, TIOAATimerCancel);
     STEP(t, TIOAAEventStall, false, TIOAATimerKeep); assert(!t.playing && t.speaking);}  // our speech still runs
    // A player that is still playing when a stale timer fires: nothing.
    {TIOAATurn t = {0};
     STEP(t, TIOAAEventCreate, true, TIOAATimerCancel);
     assert(TIOAAOnTimer(&t, false, Ours) == TIOAAFireNothing && t.owned);}
}

int main(void) {
    @autoreleasepool {
        Rules();
        Turns();
        printf("PASS assistant audio: eligibility, session-in-use, wake window, still-ours and turn-end rules\n");
    }
    return 0;
}
