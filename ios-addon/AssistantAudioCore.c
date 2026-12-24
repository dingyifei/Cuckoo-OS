#include "AssistantAudioCore.h"

bool TIOAASessionInUse(TIOAASession s) {
    if (s.category == TIOAACategoryRecord || s.category == TIOAACategoryMultiRoute) return true;
    if (s.category != TIOAACategoryPlayAndRecord) return false;
    // The stock answer player's own shape (left behind by an earlier stock answer) is not a microphone owner.
    return !(s.defaultMode && s.options == TIOAAStockPlayerOptions);
}

TIOAAReason TIOAAEligibility(bool enabled, bool wakeRecent, bool callActive, bool volumeKeys, TIOAASession s) {
    if (!enabled) return TIOAAReasonOff;
    if (callActive) return TIOAAReasonCall;
    if (volumeKeys) return TIOAAReasonVolumeKeys;
    if (TIOAASessionInUse(s)) return TIOAAReasonSessionInUse;
    if (!wakeRecent) return TIOAAReasonNoWake;
    return TIOAAEligible;
}

bool TIOAAWakeRecent(double now, double lastActivity) {
    return lastActivity > 0 && now >= lastActivity && now - lastActivity < TIOAAWakeWindowSeconds;
}

bool TIOAAStillOurs(bool owned, TIOAASession s) {
    return owned && s.category == TIOAACategoryPlayback && s.defaultMode && s.options == 0;
}

// Arms the release once nothing of ours plays: the short delay after a complete response, the long one otherwise.
static TIOAATimer ReleaseTimer(const TIOAATurn *t) {
    if (!t->owned || t->playing || t->speaking) return TIOAATimerKeep;
    return t->complete ? TIOAATimerEnd : TIOAATimerFallback;
}

TIOAATimer TIOAATurnStep(TIOAATurn *t, TIOAAEvent e, bool took) {
    switch (e) {
    case TIOAAEventWake:
        // A new round: the answer it brings cancels the release. If none comes (the listener reopened and timed out),
        // the long release still returns the session.
        t->complete = false;
        if (t->owned && !t->playing && !t->speaking) return TIOAATimerFallback;
        return TIOAATimerCancel;
    case TIOAAEventCreate:
        t->playing = true;
        t->sendFinished = false;
        t->owned = took;
        return TIOAATimerCancel;
    case TIOAAEventStart:
        t->playing = true;
        return TIOAATimerCancel;
    case TIOAAEventSendFinish:
        t->sendFinished = true;
        return TIOAATimerKeep;
    case TIOAAEventDrained:
        // The queue also drains between chunks while audio still streams in; only the drain after onSendFinish ends it.
        if (!t->sendFinished) return TIOAATimerKeep;
        t->sendFinished = false;
        t->playing = false;
        return ReleaseTimer(t);
    case TIOAAEventDestroy:
        t->sendFinished = false;
        t->playing = false;
        return ReleaseTimer(t);
    case TIOAAEventComplete:
        t->complete = true;
        return ReleaseTimer(t);
    case TIOAAEventSpeechBegin:
        t->speaking = true;
        t->owned = true;
        return TIOAATimerCancel;
    case TIOAAEventStall:
        if (!t->playing) return TIOAATimerKeep;
        t->sendFinished = false;
        t->playing = false;
        return ReleaseTimer(t);
    case TIOAAEventSpeechEnd:
        t->speaking = false;
        // Our own speech ends when its final text was spoken (or it was cut off): the short delay, unless the player
        // still plays.
        if (!t->owned || t->playing) return TIOAATimerKeep;
        return TIOAATimerEnd;
    }
    return TIOAATimerKeep;
}

double TIOAAWatchdogSeconds(const TIOAATurn *t) {
    if (!t->owned || !t->playing) return 0;
    return t->sendFinished ? TIOAAStallAfterSendFinishSeconds : TIOAAStallSeconds;
}

TIOAAFire TIOAAOnTimer(TIOAATurn *t, bool callActive, TIOAASession s) {
    if (!t->owned || t->playing || t->speaking) return TIOAAFireNothing;
    if (!TIOAAStillOurs(t->owned, s)) { t->owned = false; return TIOAAFireDisown; }
    if (callActive) return TIOAAFireRetry;
    t->owned = false;
    return TIOAAFireRelease;
}

bool TIOAARests(TIOAAFire f, double playerQuiet, TIOAASession s) {
    return f == TIOAAFireRelease && playerQuiet >= TIOAAEndSeconds && TIOAAStillOurs(true, s);
}

bool TIOAAPutsBack(bool took, bool owned, double playerQuiet, TIOAASession s) {
    return took && !owned && playerQuiet >= TIOAAEndSeconds && TIOAAStillOurs(true, s);
}

bool TIOAARefusalPutsBack(TIOAASession before, TIOAASession refused) {
    return before.category == TIOAACategoryPlayAndRecord && before.options != 0 &&
        refused.category == TIOAACategoryPlayAndRecord && refused.defaultMode && refused.options == 0;
}

const char *TIOAAReasonName(TIOAAReason r) {
    switch (r) {
    case TIOAAEligible: return "eligible";
    case TIOAAReasonOff: return "off";
    case TIOAAReasonNoWake: return "noWake";
    case TIOAAReasonCall: return "call";
    case TIOAAReasonVolumeKeys: return "volumeKeys";
    case TIOAAReasonSessionInUse: return "sessionInUse";
    }
    return "?";
}

const char *TIOAAEventName(TIOAAEvent e) {
    switch (e) {
    case TIOAAEventWake: return "wake";
    case TIOAAEventCreate: return "player.create";
    case TIOAAEventStart: return "player.start";
    case TIOAAEventSendFinish: return "player.sendFinish";
    case TIOAAEventDrained: return "player.drained";
    case TIOAAEventDestroy: return "player.destroy";
    case TIOAAEventComplete: return "response.complete";
    case TIOAAEventSpeechBegin: return "speech.begin";
    case TIOAAEventSpeechEnd: return "speech.end";
    case TIOAAEventStall: return "player.stall";
    }
    return "?";
}

const char *TIOAAFireName(TIOAAFire f) {
    switch (f) {
    case TIOAAFireNothing: return "nothing";
    case TIOAAFireRelease: return "release";
    case TIOAAFireDisown: return "disown";
    case TIOAAFireRetry: return "retry";
    }
    return "?";
}
