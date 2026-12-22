// One question to Hermes (HermesTurn.c): every way a run can go, on a made-up clock, and then many random ones against
// the rules that must always hold. No network.
#import <Foundation/Foundation.h>
#include <assert.h>
#include <stdio.h>
#include "HermesTurn.h"

static TIOHermesStep S(TIOHermesRun *r, TIOHermesEvent e, double now) {return TIOHermesTake(r, e, now, 0, 0);}
static TIOHermesStep Refuse(TIOHermesRun *r, double now, int http, double wait) {return TIOHermesTake(r, TIOHermesEventRefused, now, http, wait);}
static TIOHermesStep Asks(TIOHermesRun *r, double now, int question) {return TIOHermesTake(r, TIOHermesEventNeedsOK, now, question, 0);}
static void Is(TIOHermesStep s, unsigned actions, TIOHermesProblem problem) {
    if (s.actions != actions || s.problem != problem) fprintf(stderr, "got 0x%x/%d, want 0x%x/%d\n", s.actions, s.problem, actions, problem);
    assert(s.actions == actions && s.problem == problem);
}
static TIOHermesRun Asked(double now) {
    TIOHermesRun r = TIOHermesMake(TIOHermesDefaults());
    assert(TIOHermesNextTick(&r) == 0);
    Is(S(&r, TIOHermesEventStart, now), TIOHermesSendStart, 0);
    assert(r.phase == TIOHermesStarting && r.open);
    return r;
}
static TIOHermesRun Joined(double now) {
    TIOHermesRun r = Asked(now);
    Is(S(&r, TIOHermesEventAccepted, now), TIOHermesOpenStream | TIOHermesKeep, 0);
    assert(r.phase == TIOHermesStreaming);
    return r;
}
static TIOHermesRun Gone(double now) {   // away since now + 25, next state request at now + 30
    TIOHermesRun r = Joined(now);
    Is(S(&r, TIOHermesEventTick, now + 8), TIOHermesShowWorking, 0);
    Is(S(&r, TIOHermesEventActivity, now + 20), 0, 0);
    Is(S(&r, TIOHermesEventTick, now + 25), TIOHermesCloseRequest | TIOHermesShowLater, 0);
    assert(r.phase == TIOHermesAway && TIOHermesNextTick(&r) == now + 30);
    return r;
}

static void QuickAnswer(void) {
    TIOHermesRun r = Joined(100);
    assert(TIOHermesNextTick(&r) == 108);
    Is(S(&r, TIOHermesEventText, 102), 0, 0);
    // Text is on the glasses: no "working" line any more.
    assert(TIOHermesNextTick(&r) == 127);
    Is(S(&r, TIOHermesEventTick, 109), 0, 0);
    Is(S(&r, TIOHermesEventDone, 110), TIOHermesCloseRequest | TIOHermesShowAnswerEnd | TIOHermesForget, 0);
    assert(r.phase == TIOHermesEnded && TIOHermesNextTick(&r) == 0);
    Is(S(&r, TIOHermesEventDone, 111), 0, 0);
    Is(S(&r, TIOHermesEventStop, 111), 0, 0);
}

static void LongAnswer(void) {
    // Text that keeps coming holds the turn, up to 120 seconds.
    TIOHermesRun r = Joined(0.5);
    for (double t = 10; t < 120; t += 10) {Is(S(&r, TIOHermesEventText, t), 0, 0);Is(S(&r, TIOHermesEventTick, t + 1), 0, 0);}
    Is(S(&r, TIOHermesEventTick, 120.5), TIOHermesCloseRequest | TIOHermesShowLater, 0);
    // 25 seconds without text release it, also when some came before.
    r = Joined(0.5);
    Is(S(&r, TIOHermesEventText, 5), 0, 0);
    Is(S(&r, TIOHermesEventActivity, 14), 0, 0);
    Is(S(&r, TIOHermesEventActivity, 24), 0, 0);
    Is(S(&r, TIOHermesEventTick, 29), 0, 0);
    Is(S(&r, TIOHermesEventTick, 30), TIOHermesCloseRequest | TIOHermesShowLater, 0);
}

static void Background(void) {
    TIOHermesRun r = Gone(0.5);
    Is(S(&r, TIOHermesEventTick, 29), 0, 0);
    // The pause between two state requests grows from 5 to 60 seconds.
    double at = 30.5, pauses[] = {10, 20, 40, 60, 60};
    for (unsigned i = 0; i < 5; i++) {
        Is(S(&r, TIOHermesEventTick, at), TIOHermesAskState, 0);
        Is(S(&r, TIOHermesEventRunning, at), 0, 0);
        assert(TIOHermesNextTick(&r) == at + pauses[i]);
        at += pauses[i];
    }
    // The app slept for an hour: the late tick asks at once.
    Is(S(&r, TIOHermesEventTick, 3600), TIOHermesAskState, 0);
    Is(S(&r, TIOHermesEventDone, 3601), TIOHermesCloseRequest | TIOHermesNotifyDone | TIOHermesForget, 0);

    TIOHermesEvent ends[] = {TIOHermesEventFailed, TIOHermesEventCancelled, TIOHermesEventInterrupted};
    TIOHermesProblem why[] = {TIOHermesRunFailed, TIOHermesRunStopped, TIOHermesRestarted};
    for (unsigned i = 0; i < 3; i++) {
        r = Gone(0.5);
        S(&r, TIOHermesEventTick, 31);
        Is(S(&r, ends[i], 32), TIOHermesCloseRequest | TIOHermesNotifyProblem | TIOHermesForget, why[i]);
        r = Joined(0.5);
        Is(S(&r, ends[i], 3), TIOHermesCloseRequest | TIOHermesShowProblem | TIOHermesForget, why[i]);
    }

    // One task more than allowed is stopped, and the wearer is told.
    TIOHermesRules full = TIOHermesDefaults();full.mayLeave = false;
    r = TIOHermesMake(full);
    S(&r, TIOHermesEventStart, 1);S(&r, TIOHermesEventAccepted, 1);S(&r, TIOHermesEventActivity, 20);
    Is(S(&r, TIOHermesEventTick, 26), TIOHermesCloseRequest | TIOHermesPostStop | TIOHermesKeep | TIOHermesShowProblem, TIOHermesTooMany);
    assert(r.phase == TIOHermesStopping);
    Is(S(&r, TIOHermesEventStopTaken, 27), TIOHermesForget, 0);
}

static void Restart(void) {
    // A run id found in storage: ask at once, and give up after 23 hours.
    TIOHermesRun r = TIOHermesRestore(TIOHermesDefaults(), 50, 600, false);
    assert(r.phase == TIOHermesAway && TIOHermesNextTick(&r) == 50);
    Is(S(&r, TIOHermesEventTick, 50), TIOHermesAskState, 0);
    Is(Refuse(&r, 51, 404, 0), TIOHermesNotifyProblem | TIOHermesForget, TIOHermesLost);
    r = TIOHermesRestore(TIOHermesDefaults(), 50, 23 * 3600, false);
    Is(S(&r, TIOHermesEventTick, 50), TIOHermesNotifyProblem | TIOHermesForget, TIOHermesLost);
    // A clock that was set back gives a negative age: it counts as new.
    r = TIOHermesRestore(TIOHermesDefaults(), 50, -10, false);
    assert(r.startedAt == 50);
    // The app ended while a stop was still on its way: it is sent again, and nothing is asked or shown.
    r = TIOHermesRestore(TIOHermesDefaults(), 50, 600, true);
    Is(S(&r, TIOHermesEventTick, 50), TIOHermesPostStop, 0);
    Is(S(&r, TIOHermesEventStopTaken, 51), TIOHermesForget, 0);
}

static void NoStart(void) {
    // No connection: again after 1, 2 and 4 seconds; the next try would be after the 12 seconds are over.
    TIOHermesRun r = Asked(1);
    double at = 1, pauses[] = {1, 2, 4};
    for (unsigned i = 0; i < 3; i++) {
        Is(S(&r, TIOHermesEventNoLink, at), 0, 0);
        assert(TIOHermesNextTick(&r) == at + pauses[i]);
        at += pauses[i];
        Is(S(&r, TIOHermesEventTick, at), TIOHermesSendStart, 0);
    }
    // Nothing was ever sent, so there is nothing to look for.
    Is(S(&r, TIOHermesEventNoLink, at), TIOHermesShowProblem, TIOHermesNoConnection);
    assert(r.phase == TIOHermesEnded);
    // A refused certificate ends it at once, and nothing is kept.
    TIOHermesRules keeps = TIOHermesDefaults();keeps.keeps = true;
    r = TIOHermesMake(keeps);S(&r, TIOHermesEventStart, 1);
    Is(TIOHermesTake(&r, TIOHermesEventNoLink, 1, 1, 0), TIOHermesShowProblem, TIOHermesNoConnection);
    assert(r.phase == TIOHermesEnded && !r.open);

    int codes[] = {401, 403, 404, 405, 400, 409, 413, 302, 0};
    TIOHermesProblem why[] = {TIOHermesBadToken, TIOHermesBadToken, TIOHermesNotHermes, TIOHermesNotHermes, TIOHermesRejected, TIOHermesRejected, TIOHermesRejected, TIOHermesRejected, TIOHermesRejected};
    for (unsigned i = 0; i < 9; i++) {r = Asked(1);Is(Refuse(&r, 2, codes[i], 0), TIOHermesShowProblem, why[i]);}

    // Busy and down are tried again; Retry-After counts when it is longer than our own pause.
    r = Asked(1);
    Is(Refuse(&r, 2, 429, 5), 0, 0);
    assert(TIOHermesNextTick(&r) == 7);
    Is(S(&r, TIOHermesEventTick, 7), TIOHermesSendStart, 0);
    Is(S(&r, TIOHermesEventAccepted, 7.5), TIOHermesOpenStream | TIOHermesKeep, 0);
    r = Asked(1);Is(Refuse(&r, 2, 429, 30), TIOHermesShowProblem, TIOHermesBusy);
    r = Asked(1);Is(Refuse(&r, 2, 503, 30), TIOHermesShowProblem, TIOHermesDown);

    // No answer at all: the wearer is told after 12 seconds, and a run that was accepted after that is stopped.
    r = Asked(1);
    assert(TIOHermesNextTick(&r) == 13);
    Is(S(&r, TIOHermesEventTick, 13), TIOHermesShowProblem, TIOHermesNoConnection);
    assert(r.phase == TIOHermesDropping);
    Is(S(&r, TIOHermesEventAccepted, 20), TIOHermesPostStop | TIOHermesKeep, 0);
    Is(S(&r, TIOHermesEventStopTaken, 21), TIOHermesForget, 0);
}

// A start whose answer got lost: Hermes may be working on it. The same start gives the id, and the run is stopped.
static void LostStart(void) {
    TIOHermesRun r = Asked(1);
    Is(S(&r, TIOHermesEventBroken, 2), 0, 0);
    Is(S(&r, TIOHermesEventTick, 3), TIOHermesSendStart, 0);
    Is(S(&r, TIOHermesEventNoLink, 3), 0, 0);
    Is(S(&r, TIOHermesEventTick, 5), TIOHermesSendStart, 0);
    Is(S(&r, TIOHermesEventNoLink, 5), 0, 0);
    Is(S(&r, TIOHermesEventTick, 9), TIOHermesSendStart, 0);
    Is(S(&r, TIOHermesEventNoLink, 9), TIOHermesShowProblem, TIOHermesNoConnection);
    assert(r.phase == TIOHermesDropping && TIOHermesNextTick(&r) == 17);
    Is(S(&r, TIOHermesEventTick, 17), TIOHermesSendStart, 0);
    Is(S(&r, TIOHermesEventNoLink, 17), 0, 0);
    assert(TIOHermesNextTick(&r) == 33);
    Is(S(&r, TIOHermesEventTick, 33), TIOHermesSendStart, 0);
    Is(S(&r, TIOHermesEventAccepted, 34), TIOHermesPostStop | TIOHermesKeep, 0);

    // Not longer than ten minutes: after that the start might do an old job anew.
    r = Asked(1);S(&r, TIOHermesEventTick, 13);
    assert(TIOHermesNextTick(&r) == 51);
    Is(S(&r, TIOHermesEventTick, 51), TIOHermesCloseRequest, 0);
    Is(S(&r, TIOHermesEventTick, 601), 0, 0);
    assert(r.phase == TIOHermesEnded);

    // A 429 comes only when Hermes does not know the key: none of the starts arrived. A 502 says nothing about it.
    r = Asked(1);S(&r, TIOHermesEventBroken, 2);S(&r, TIOHermesEventTick, 3);
    Is(Refuse(&r, 3, 429, 30), TIOHermesShowProblem, TIOHermesBusy);assert(r.phase == TIOHermesEnded);
    r = Asked(1);Is(Refuse(&r, 2, 502, 30), TIOHermesShowProblem, TIOHermesDown);assert(r.phase == TIOHermesDropping);
    Is(S(&r, TIOHermesEventTick, 32), TIOHermesSendStart, 0);
    Is(Refuse(&r, 33, 409, 0), 0, 0);assert(r.phase == TIOHermesEnded);
}

// A question that Hermes can't take now is kept, and the same start goes out until Hermes has it.
static TIOHermesRules Keeping(void) {TIOHermesRules k = TIOHermesDefaults();k.keeps = k.mayLeave = true;return k;}
static TIOHermesRun Kept(double now) {   // kept at now + 7, the next start at now + 37
    TIOHermesRun r = TIOHermesMake(Keeping());S(&r, TIOHermesEventStart, now);
    double at = now, pauses[] = {1, 2, 4};
    for (unsigned i = 0; i < 3; i++) {Is(S(&r, TIOHermesEventNoLink, at), 0, 0);at += pauses[i];Is(S(&r, TIOHermesEventTick, at), TIOHermesSendStart, 0);}
    Is(S(&r, TIOHermesEventNoLink, at), TIOHermesShowKept | TIOHermesKeep, 0);
    assert(r.phase == TIOHermesWaiting && !r.unsure && TIOHermesNextTick(&r) == now + 37);
    return r;
}
static void Waits(void) {
    // Pauses from 30 seconds to 5 minutes. Each start is stored as one that may arrive before it goes out.
    TIOHermesRun r = Kept(1);
    double at = 38, pauses[] = {60, 120, 240, 300, 300};
    for (unsigned i = 0; i < 5; i++) {
        Is(S(&r, TIOHermesEventTick, at - 1), 0, 0);
        Is(S(&r, TIOHermesEventTick, at), TIOHermesSendStart | TIOHermesKeep, 0);
        Is(S(&r, TIOHermesEventNoLink, at), TIOHermesKeep, 0);
        assert(!r.unsure && TIOHermesNextTick(&r) == at + pauses[i]);
        at += pauses[i];
    }
    // In reach again: at once, and not a second time while that start is out.
    Is(S(&r, TIOHermesEventLink, at - 100), TIOHermesSendStart | TIOHermesKeep, 0);
    Is(S(&r, TIOHermesEventLink, at - 99), 0, 0);
    // If that one fails too, the pauses begin again with the shortest.
    TIOHermesRun again = r;
    Is(S(&again, TIOHermesEventNoLink, at - 98), TIOHermesKeep, 0);assert(TIOHermesNextTick(&again) == at - 68);
    // Taken: a background task like any other, whose day begins now.
    Is(S(&r, TIOHermesEventAccepted, at - 98), TIOHermesKeep, 0);
    assert(r.phase == TIOHermesAway && TIOHermesNextTick(&r) == at - 93);
    Is(S(&r, TIOHermesEventTick, 23 * 3600 + 2), TIOHermesAskState, 0);
    Is(S(&r, TIOHermesEventDone, 23 * 3600 + 3), TIOHermesCloseRequest | TIOHermesNotifyDone | TIOHermesForget, 0);

    // No answer within 12 seconds: kept, and the request that is still open may bring the run.
    r = TIOHermesMake(Keeping());S(&r, TIOHermesEventStart, 1);
    Is(S(&r, TIOHermesEventTick, 13), TIOHermesShowKept | TIOHermesKeep, 0);
    assert(r.open && r.last == TIOHermesNoConnection && TIOHermesNextTick(&r) == 51);
    TIOHermesRun late = r;
    Is(S(&late, TIOHermesEventAccepted, 20), TIOHermesKeep, 0);assert(late.phase == TIOHermesAway);
    Is(S(&r, TIOHermesEventTick, 51), TIOHermesCloseRequest | TIOHermesKeep, 0);assert(r.unsure && TIOHermesNextTick(&r) == 81);

    // Busy and down are kept too, and Retry-After counts. A refused key or address waits for the wearer; a refused question ends.
    r = TIOHermesMake(Keeping());S(&r, TIOHermesEventStart, 1);Is(Refuse(&r, 2, 503, 400), TIOHermesShowKept | TIOHermesKeep, 0);assert(TIOHermesNextTick(&r) == 402);
    int codes[] = {401, 403, 404, 405, 408, 429, 500, 503};
    TIOHermesProblem why[] = {TIOHermesBadToken, TIOHermesBadToken, TIOHermesNotHermes, TIOHermesNotHermes, TIOHermesNotHermes, TIOHermesBusy, TIOHermesDown, TIOHermesDown};
    for (unsigned i = 0; i < 8; i++) {
        r = Kept(1);S(&r, TIOHermesEventTick, 38);Is(Refuse(&r, 39, codes[i], 400), TIOHermesKeep, 0);
        assert(r.phase == TIOHermesWaiting && r.last == why[i] && r.unsure == (codes[i] == 500) && TIOHermesNextTick(&r) == 439);
    }
    r = Kept(1);S(&r, TIOHermesEventTick, 38);Is(Refuse(&r, 39, 400, 0), TIOHermesNotifyProblem | TIOHermesForget, TIOHermesRejected);
    // A first start with a wrong key or address is not kept.
    for (unsigned i = 0; i < 4; i++) {r = TIOHermesMake(Keeping());S(&r, TIOHermesEventStart, 1);Is(Refuse(&r, 2, codes[i], 0), TIOHermesShowProblem, why[i]);}

    // Deleted: never sent again, also with a start out.
    r = Kept(1);Is(S(&r, TIOHermesEventStop, 20), TIOHermesForget, 0);assert(r.phase == TIOHermesEnded && !TIOHermesNextTick(&r));
    r = Kept(1);S(&r, TIOHermesEventTick, 38);Is(S(&r, TIOHermesEventStop, 39), TIOHermesCloseRequest | TIOHermesForget, 0);
    // 23 hours after the question it is given up.
    r = Kept(1);Is(S(&r, TIOHermesEventTick, 1 + 23 * 3600), TIOHermesNotifyProblem | TIOHermesForget, TIOHermesUnsent);
    // As many background tasks as allowed: it waits without a start.
    r = Kept(1);r.rules.mayLeave = false;Is(S(&r, TIOHermesEventLink, 20), 0, 0);assert(TIOHermesNextTick(&r) == 50);
    // No room: the problem line says so, and one that may have arrived is stopped as before.
    TIOHermesRules full = Keeping();full.full = true;
    r = TIOHermesMake(full);S(&r, TIOHermesEventStart, 1);Is(Refuse(&r, 2, 503, 30), TIOHermesShowProblem, TIOHermesFull);assert(r.phase == TIOHermesEnded);
    r = TIOHermesMake(full);S(&r, TIOHermesEventStart, 1);Is(S(&r, TIOHermesEventTick, 13), TIOHermesShowProblem, TIOHermesFull);assert(r.phase == TIOHermesDropping);
    // A stop before the turn ended keeps nothing.
    r = TIOHermesMake(Keeping());S(&r, TIOHermesEventStart, 1);S(&r, TIOHermesEventNoLink, 1);Is(S(&r, TIOHermesEventStop, 1), 0, 0);assert(r.phase == TIOHermesEnded);
    // Found in storage: at once, with the age it has.
    r = TIOHermesRestoreWaiting(Keeping(), 50, 600, true);assert(r.unsure);Is(S(&r, TIOHermesEventTick, 50), TIOHermesSendStart | TIOHermesKeep, 0);
    r = TIOHermesRestoreWaiting(Keeping(), 50, 23 * 3600, false);Is(S(&r, TIOHermesEventTick, 50), TIOHermesNotifyProblem | TIOHermesForget, TIOHermesUnsent);
}

static void Links(void) {
    // The stream breaks and is joined again; news resets the count.
    TIOHermesRun r = Joined(1);
    Is(S(&r, TIOHermesEventText, 2), 0, 0);
    Is(S(&r, TIOHermesEventBroken, 3), 0, 0);
    Is(S(&r, TIOHermesEventTick, 4), TIOHermesOpenStream, 0);
    Is(S(&r, TIOHermesEventBroken, 4), 0, 0);
    assert(TIOHermesNextTick(&r) == 6);
    Is(S(&r, TIOHermesEventTick, 6), TIOHermesOpenStream, 0);
    Is(S(&r, TIOHermesEventActivity, 6), 0, 0);
    Is(S(&r, TIOHermesEventBroken, 7), 0, 0);
    assert(TIOHermesNextTick(&r) == 8);
    // Still broken when the turn ends: the text says so.
    Is(S(&r, TIOHermesEventTick, 27), TIOHermesShowLaterNoLink, 0);

    // A stream without even a keepalive is closed and joined again.
    TIOHermesRules slow = TIOHermesDefaults();slow.leaveAfter = 60;
    r = TIOHermesMake(slow);S(&r, TIOHermesEventStart, 1);S(&r, TIOHermesEventAccepted, 1);
    Is(S(&r, TIOHermesEventText, 2), 0, 0);
    Is(S(&r, TIOHermesEventTick, 27), TIOHermesCloseRequest, 0);
    Is(S(&r, TIOHermesEventTick, 28), TIOHermesOpenStream, 0);

    // The stream is gone on the server (the app slept for minutes): the state has the answer.
    r = Joined(1);
    S(&r, TIOHermesEventText, 2);S(&r, TIOHermesEventBroken, 3);S(&r, TIOHermesEventTick, 4);
    Is(Refuse(&r, 5, 404, 0), TIOHermesAskState, 0);
    Is(S(&r, TIOHermesEventRunning, 6), 0, 0);
    Is(S(&r, TIOHermesEventTick, TIOHermesNextTick(&r)), TIOHermesAskState, 0);
    Is(S(&r, TIOHermesEventDone, 17), TIOHermesCloseRequest | TIOHermesShowAnswerEnd | TIOHermesForget, 0);
    r = Joined(1);Refuse(&r, 2, 404, 0);
    Is(Refuse(&r, 3, 404, 0), TIOHermesShowProblem | TIOHermesForget, TIOHermesLost);

    // The key was changed on the server while the run worked.
    r = Joined(1);Is(Refuse(&r, 2, 401, 0), TIOHermesShowProblem | TIOHermesForget, TIOHermesBadToken);
    r = Gone(1);S(&r, TIOHermesEventTick, 31);Is(Refuse(&r, 32, 403, 0), TIOHermesNotifyProblem | TIOHermesForget, TIOHermesBadToken);
    r = Gone(1);S(&r, TIOHermesEventTick, 31);Is(Refuse(&r, 32, 503, 0), 0, 0);
    assert(r.phase == TIOHermesAway);
}

static void Permission(void) {
    TIOHermesRun r = Joined(1);
    Is(S(&r, TIOHermesEventNeedsOK, 5), TIOHermesCloseRequest | TIOHermesShowNeedsOK | TIOHermesNotifyNeedsOK, 0);
    assert(r.phase == TIOHermesAway && r.needsOK);
    // The same question again is no second notification; the next one is.
    S(&r, TIOHermesEventTick, 10);
    Is(S(&r, TIOHermesEventNeedsOK, 10), 0, 0);
    Is(S(&r, TIOHermesEventOKAnswered, 11), 0, 0);
    assert(TIOHermesNextTick(&r) == 16);
    Is(S(&r, TIOHermesEventTick, 16), TIOHermesAskState, 0);
    Is(S(&r, TIOHermesEventNeedsOK, 16), TIOHermesNotifyNeedsOK, 0);

    // A question that nobody answered: Hermes goes on, but its state still shows the old question, never "running".
    r = Joined(1);
    Is(Asks(&r, 5, 71), TIOHermesCloseRequest | TIOHermesShowNeedsOK | TIOHermesNotifyNeedsOK, 0);
    for (unsigned i = 0; i < 10; i++) {
        double at = TIOHermesNextTick(&r);
        Is(S(&r, TIOHermesEventTick, at), TIOHermesAskState, 0);
        Is(Asks(&r, at, 71), 0, 0);
    }
    double at = TIOHermesNextTick(&r);
    S(&r, TIOHermesEventTick, at);Is(Asks(&r, at, 72), TIOHermesNotifyNeedsOK, 0);
    // A state that was on its way while the wearer answered brings the same question once more.
    Is(S(&r, TIOHermesEventOKAnswered, at + 1), 0, 0);
    at = TIOHermesNextTick(&r);
    S(&r, TIOHermesEventTick, at);Is(Asks(&r, at, 72), 0, 0);
    at = TIOHermesNextTick(&r);
    S(&r, TIOHermesEventTick, at);Is(S(&r, TIOHermesEventRunning, at), 0, 0);
    assert(!r.needsOK);
}

static void Stops(void) {
    TIOHermesRun r = TIOHermesMake(TIOHermesDefaults());
    Is(S(&r, TIOHermesEventStop, 1), 0, 0);
    Is(S(&r, TIOHermesEventStart, 2), 0, 0);
    // Before the run id is known: the run is stopped as soon as it is.
    r = Asked(1);
    Is(S(&r, TIOHermesEventStop, 2), 0, 0);
    Is(S(&r, TIOHermesEventAccepted, 3), TIOHermesPostStop | TIOHermesKeep, 0);
    r = Asked(1);S(&r, TIOHermesEventStop, 2);Is(S(&r, TIOHermesEventNoLink, 3), 0, 0);assert(r.phase == TIOHermesEnded);
    r = Asked(1);S(&r, TIOHermesEventStop, 2);Is(S(&r, TIOHermesEventBroken, 3), 0, 0);assert(r.phase == TIOHermesDropping);
    r = Asked(1);S(&r, TIOHermesEventNoLink, 2);Is(S(&r, TIOHermesEventStop, 2.5), 0, 0);assert(r.phase == TIOHermesEnded);
    r = Asked(1);S(&r, TIOHermesEventBroken, 2);Is(S(&r, TIOHermesEventStop, 2.5), 0, 0);assert(r.phase == TIOHermesDropping);
    Is(S(&r, TIOHermesEventTick, 3), TIOHermesSendStart, 0);

    r = Joined(1);
    Is(S(&r, TIOHermesEventStop, 2), TIOHermesCloseRequest | TIOHermesPostStop | TIOHermesKeep, 0);
    Is(S(&r, TIOHermesEventText, 3), 0, 0);
    Is(S(&r, TIOHermesEventStopTaken, 3), TIOHermesForget, 0);
    assert(r.phase == TIOHermesEnded);
    r = Gone(1);
    Is(S(&r, TIOHermesEventStop, 28), TIOHermesPostStop | TIOHermesKeep, 0);

    // The link is down: the id stays, and the stop is sent again until Hermes has it.
    r = Joined(1);S(&r, TIOHermesEventBroken, 3);
    Is(S(&r, TIOHermesEventStop, 3.5), TIOHermesPostStop | TIOHermesKeep, 0);
    double at = 3.5, pauses[] = {1, 2, 4, 8, 16, 32, 60, 60};
    for (unsigned i = 0; i < 8; i++) {
        Is(S(&r, i % 2 ? TIOHermesEventNoLink : TIOHermesEventBroken, at), 0, 0);
        assert(r.phase == TIOHermesStopping && TIOHermesNextTick(&r) == at + pauses[i]);
        at += pauses[i];
        Is(S(&r, TIOHermesEventTick, at), TIOHermesPostStop, 0);
    }
    Is(Refuse(&r, at, 503, 0), 0, 0);
    at = TIOHermesNextTick(&r);
    Is(S(&r, TIOHermesEventTick, at), TIOHermesPostStop, 0);
    // No answer at all counts as a failure too.
    Is(S(&r, TIOHermesEventTick, at + 25), TIOHermesCloseRequest, 0);
    Is(S(&r, TIOHermesEventTick, TIOHermesNextTick(&r)), TIOHermesPostStop, 0);
    // 404: Hermes does not know the run any more, so nothing is left to stop.
    Is(Refuse(&r, at + 90, 404, 0), TIOHermesForget, 0);
    // The key is not taken any more, or a day is over: the wearer hears that the stop never arrived.
    r = Joined(1);S(&r, TIOHermesEventStop, 2);
    Is(Refuse(&r, 3, 401, 0), TIOHermesNotifyProblem | TIOHermesForget, TIOHermesNotStopped);
    r = TIOHermesRestore(TIOHermesDefaults(), 50, 23 * 3600, true);
    Is(S(&r, TIOHermesEventTick, 50), TIOHermesNotifyProblem | TIOHermesForget, TIOHermesNotStopped);
}

// Random events at random times. What must hold whatever happens:
static void Anything(void) {
    uint32_t seed = 20261215;
    unsigned ended = 0;
    for (unsigned game = 0; game < 3000; game++) {
        TIOHermesRules rules = TIOHermesDefaults();rules.mayLeave = game % 5 != 0;rules.keeps = game % 3 != 0;rules.full = game % 7 == 0;
        TIOHermesRun r = TIOHermesMake(rules);
        double now = 1;
        bool known = false, open = false, kept = false, stopped = false, stopping = false, turnOver = false, deleted = false;
        unsigned results = 0;
        for (unsigned i = 0; i < 60; i++) {
            seed = seed * 1664525u + 1013904223u;
            unsigned n = seed >> 8;
            TIOHermesEvent e = i ? (TIOHermesEvent)(n % (TIOHermesEventTick + 1)) : TIOHermesEventStart;
            if (i && n % 3 == 0) e = TIOHermesEventTick;
            static const int codes[] = {400, 401, 404, 429, 500, 503};
            // Only what can happen: a request must be open for anything that comes from the server.
            if (i && !open && e != TIOHermesEventTick && e != TIOHermesEventStop && e != TIOHermesEventOKAnswered && e != TIOHermesEventLink) e = TIOHermesEventTick;
            if (open && (r.phase == TIOHermesStarting || r.phase == TIOHermesDropping || r.phase == TIOHermesWaiting)) {
                if (e != TIOHermesEventTick && e != TIOHermesEventLink && e != TIOHermesEventStop && e != TIOHermesEventRefused && e != TIOHermesEventBroken && e != TIOHermesEventNoLink) e = TIOHermesEventAccepted;
            } else if (open && r.phase == TIOHermesStopping) {
                if (e != TIOHermesEventTick && e != TIOHermesEventStop && e != TIOHermesEventRefused && e != TIOHermesEventBroken && e != TIOHermesEventNoLink) e = TIOHermesEventStopTaken;
            } else if (open && i && (e == TIOHermesEventAccepted || e == TIOHermesEventStart || e == TIOHermesEventStopTaken)) e = TIOHermesEventActivity;
            if (e == TIOHermesEventStop && n % 7) e = TIOHermesEventTick;
            if (e == TIOHermesEventAccepted) known = true;
            bool answers = e == TIOHermesEventAccepted || e == TIOHermesEventRefused || e == TIOHermesEventBroken || e == TIOHermesEventNoLink || e == TIOHermesEventRunning || e == TIOHermesEventStopTaken;
            if (answers) open = false;
            TIOHermesPhase before = r.phase;
            TIOHermesStep s = TIOHermesTake(&r, e, now, codes[n / 64 % 6], n % 11);
            unsigned a = s.actions;
            if (before == TIOHermesEnded) assert(!a);
            // One request at a time.
            unsigned opens = a & (TIOHermesSendStart | TIOHermesOpenStream | TIOHermesAskState | TIOHermesPostStop);
            assert(!(opens & (opens - 1)));
            if (a & TIOHermesCloseRequest) open = false;
            if (opens) {assert(!open);open = true;}
            if ((e == TIOHermesEventNeedsOK) && r.phase == TIOHermesAway) open = false;
            assert(r.open == open || r.phase == TIOHermesEnded);
            // A run is only streamed, asked for or stopped once its id is known.
            if (a & (TIOHermesOpenStream | TIOHermesAskState | TIOHermesPostStop)) assert(known);
            // The turn ends once, and nothing is shown after that; notifications come only then.
            if (a & (TIOHermesEndsTurn | TIOHermesShowWorking)) assert(!turnOver && !stopped);
            unsigned ending = a & TIOHermesEndsTurn;
            assert(!(ending & (ending - 1)));
            if (ending) turnOver = true;
            if (a & (TIOHermesNotifyDone | TIOHermesNotifyNeedsOK)) assert(turnOver && !stopped);
            // After a stop the only news is that it never arrived.
            if (a & TIOHermesNotifyProblem) assert(s.problem == TIOHermesNotStopped ? stopping : turnOver && !stopped);
            // Once Hermes has it, or the wearer deleted it, a question is never sent again; a kept one is stored before each start.
            if (a & TIOHermesSendStart) assert(!known && !deleted && (before != TIOHermesWaiting || (a & TIOHermesKeep)));
            if (e == TIOHermesEventStop && before == TIOHermesWaiting) deleted = true;
            if (r.phase == TIOHermesWaiting) assert(turnOver && (kept || (a & TIOHermesKeep)));
            // Once the run is to be stopped, it is only that: no other request, until Hermes has it or the run is given up.
            if (stopping) assert(!(a & (TIOHermesSendStart | TIOHermesOpenStream | TIOHermesAskState)));
            if (a & TIOHermesPostStop) stopping = true;
            assert(!!(a & (TIOHermesShowProblem | TIOHermesNotifyProblem)) == (s.problem != TIOHermesNoProblem));
            if (a & (TIOHermesNotifyDone | TIOHermesNotifyProblem)) assert(++results == 1 && r.phase == TIOHermesEnded);
            if (e == TIOHermesEventStop) stopped = true;
            // The stored id lives exactly as long as the run is of interest.
            if (a & TIOHermesKeep) {assert(!kept || (a & TIOHermesPostStop) || before == TIOHermesWaiting);kept = true;}
            if (a & TIOHermesForget) {assert(kept);kept = false;}
            if (r.phase == TIOHermesEnded) assert(!kept && TIOHermesNextTick(&r) == 0);
            else {
                // Something is always due, so a run cannot hang.
                double next = TIOHermesNextTick(&r);assert(next > 0);
                if (e == TIOHermesEventTick) now = n % 2 && next > now ? next : now + n % 9;
                else now += n % 4;
            }
        }
        // Left alone it ends by itself.
        for (unsigned i = 0; r.phase != TIOHermesEnded; i++) {
            assert(i < 20000);
            double next = TIOHermesNextTick(&r);if (next > now) now = next;
            TIOHermesTake(&r, TIOHermesEventTick, now, 0, 0);
        }
        ended++;
    }
    assert(ended == 3000);
}

int main(void) {@autoreleasepool {
    QuickAnswer();LongAnswer();Background();Restart();NoStart();LostStart();Waits();Links();Permission();Stops();Anything();
    puts("hermes-turn: one question from the start to the answer, a later notification, a problem or a stop");
}return 0;}
