#include "HermesTurn.h"

TIOHermesRules TIOHermesDefaults(void) {
    return (TIOHermesRules){
        .startWithin = 12,       // a start is answered at once, before the model works
        .findWithin = 600,       // after that a lost run has mostly ended, and the start might begin an old job anew
        .noteAfter = 8,
        .leaveAfter = 25,        // counted from the last text, so an answer that keeps coming is not cut off
        .longest = 120,          // as the Custom model's limit for one turn
        .silent = 25,            // Hermes sends a keepalive after 10 quiet seconds
        .retryFirst = 1, .retryMost = 8,
        .pollFirst = 5, .pollMost = 60,
        .waitFirst = 30, .waitMost = 300, // for hours perhaps, so seldom; the host tries at once when it knows better
        .forgetAfter = 23 * 3600, // Hermes keeps the state for 24 hours after its last change
        .mayLeave = true,
    };
}

TIOHermesRun TIOHermesMake(TIOHermesRules rules) {
    TIOHermesRun r = {0};
    r.rules = rules;
    return r;
}

TIOHermesRun TIOHermesRestore(TIOHermesRules rules, double now, double age, bool stopping) {
    TIOHermesRun r = TIOHermesMake(rules);
    r.phase = stopping ? TIOHermesStopping : TIOHermesAway;
    r.startedAt = r.lastText = r.lastByte = now - (age > 0 ? age : 0);
    r.nextAt = now;
    return r;
}

TIOHermesRun TIOHermesRestoreWaiting(TIOHermesRules rules, double now, double age, bool unsure) {
    TIOHermesRun r = TIOHermesRestore(rules, now, age, false);
    r.phase = TIOHermesWaiting;
    r.unsure = unsure;
    r.last = TIOHermesNoConnection;
    return r;
}

static double Doubled(double first, double most, unsigned times) {
    double d = first;
    while (times-- && d < most) d *= 2;
    return d < most ? d : most;
}

static TIOHermesStep Only(unsigned actions) {return (TIOHermesStep){actions, TIOHermesNoProblem};}

// Ends the run. An open request is closed first; the stored id goes with it.
static TIOHermesStep End(TIOHermesRun *r, unsigned actions, TIOHermesProblem problem) {
    if (r->open) actions |= TIOHermesCloseRequest;
    if (r->phase == TIOHermesStreaming || r->phase == TIOHermesAway || r->phase == TIOHermesStopping || r->phase == TIOHermesWaiting) actions |= TIOHermesForget;
    r->open = false;
    r->phase = TIOHermesEnded;
    return (TIOHermesStep){actions, problem};
}

// The end of a run as the wearer gets it: in the open turn, or as a notification once the turn is over.
static TIOHermesStep EndWith(TIOHermesRun *r, TIOHermesProblem problem) {
    bool away = r->phase == TIOHermesAway;
    if (!problem) return End(r, away ? TIOHermesNotifyDone : TIOHermesShowAnswerEnd, problem);
    return End(r, away ? TIOHermesNotifyProblem : TIOHermesShowProblem, problem);
}

static void Opened(TIOHermesRun *r, double now) {
    r->open = true;
    r->lastByte = now;
}

// The open request is over without a result: the next one comes after a growing pause.
static void Later(TIOHermesRun *r, double now) {
    bool waiting = r->phase == TIOHermesAway || (r->phase == TIOHermesStreaming && r->stateOnly);
    bool patient = waiting || r->phase == TIOHermesDropping || r->phase == TIOHermesStopping;
    r->open = false;
    if (r->phase == TIOHermesWaiting) r->nextAt = now + Doubled(r->rules.waitFirst, r->rules.waitMost, r->tries);
    else r->nextAt = now + Doubled(waiting ? r->rules.pollFirst : r->rules.retryFirst,
                                   patient ? r->rules.pollMost : r->rules.retryMost, r->tries);
    if (r->tries < 32) r->tries++;
}

// The assistant is released and the run goes on.
static TIOHermesStep Leave(TIOHermesRun *r, double now, unsigned show) {
    if (r->open) show |= TIOHermesCloseRequest;
    r->open = false;
    r->phase = TIOHermesAway;
    r->tries = 0;
    Later(r, now);
    return Only(show);
}

// The run is not wanted any more. The glasses are free at once; the id stays until Hermes has the stop.
static TIOHermesStep StopRun(TIOHermesRun *r, double now, unsigned show, TIOHermesProblem problem) {
    if (r->open) show |= TIOHermesCloseRequest;
    r->phase = TIOHermesStopping;
    r->tries = 0;
    Opened(r, now);
    return (TIOHermesStep){show | TIOHermesPostStop | TIOHermesKeep, problem};
}

// No start worked while there was time for one. One that may have arrived is looked for afterwards.
static TIOHermesStep GiveUp(TIOHermesRun *r) {
    TIOHermesProblem problem = r->last ? r->last : TIOHermesNoConnection;
    if (!r->unsure) return End(r, TIOHermesShowProblem, problem);
    r->phase = TIOHermesDropping;
    return (TIOHermesStep){TIOHermesShowProblem, problem};
}

static bool Keeps(const TIOHermesRun *r) {return r->rules.keeps && !r->rules.full;}

// Hermes did not take the question now, but may later: it is kept, or given up. A request that is still open goes on.
static TIOHermesStep NotNow(TIOHermesRun *r, double now) {
    if (!Keeps(r)) {
        if (r->rules.keeps) r->last = TIOHermesFull;
        return GiveUp(r);
    }
    double asked = r->nextAt;   // Hermes' Retry-After, when that is longer than the first pause
    r->phase = TIOHermesWaiting;
    r->tries = 0;
    if (!r->open) {
        Later(r, now);
        if (r->nextAt < asked) r->nextAt = asked;
    }
    return Only(TIOHermesShowKept | TIOHermesKeep);
}

static TIOHermesStep Starting(TIOHermesRun *r, TIOHermesEvent e, double now, int http, double wait) {
    double until = r->startedAt + r->rules.startWithin;
    switch (e) {
    case TIOHermesEventAccepted:
        r->phase = TIOHermesStreaming;
        r->tries = 0;
        Opened(r, now);
        return Only(TIOHermesOpenStream | TIOHermesKeep);
    case TIOHermesEventRefused:
        r->open = false;
        if (http == 401 || http == 403) return End(r, TIOHermesShowProblem, TIOHermesBadToken);
        if (http == 404 || http == 405) return End(r, TIOHermesShowProblem, TIOHermesNotHermes);
        if (http != 429 && http < 500) return End(r, TIOHermesShowProblem, TIOHermesRejected);
        r->last = http == 429 ? TIOHermesBusy : TIOHermesDown;
        // Hermes looks for the key before it says 429, so none of our starts arrived. 503 is a plain no.
        if (http == 429) r->unsure = false;
        else if (http != 503) r->unsure = true;
        Later(r, now);
        if (wait > 0 && r->nextAt < now + wait) r->nextAt = now + wait;
        return r->nextAt < until ? Only(0) : NotNow(r, now);
    case TIOHermesEventBroken:
        r->unsure = true;
        // fall through
    case TIOHermesEventNoLink:
        r->last = TIOHermesNoConnection;
        if (e == TIOHermesEventNoLink && http) {   // a certificate is a matter of the set-up, which another try does not change
            r->open = false;
            return GiveUp(r);
        }
        Later(r, now);
        return r->nextAt < until ? Only(0) : NotNow(r, now);
    case TIOHermesEventStop:
        if (!r->open && !r->unsure) return End(r, 0, TIOHermesNoProblem);
        r->phase = TIOHermesDropping;
        return Only(0);
    case TIOHermesEventTick:
        if (now >= until) {
            if (r->open) r->last = TIOHermesNoConnection;
            if (!r->open || Keeps(r)) return NotNow(r, now);
            // The request stays open: if it was accepted after all, the run is stopped.
            r->phase = TIOHermesDropping;
            return (TIOHermesStep){TIOHermesShowProblem, r->rules.keeps ? TIOHermesFull : TIOHermesNoConnection};
        }
        if (r->open || now < r->nextAt) return Only(0);
        Opened(r, now);
        return Only(TIOHermesSendStart);
    default:
        return Only(0);
    }
}

// The same start with the same key is the way to an id that was lost. If it never arrived, this one starts the run, and
// the stop follows as soon as the answer is here.
static TIOHermesStep Dropping(TIOHermesRun *r, TIOHermesEvent e, double now, int http) {
    switch (e) {
    case TIOHermesEventAccepted:
        r->open = false;
        return StopRun(r, now, 0, TIOHermesNoProblem);
    case TIOHermesEventRefused:
        if (http < 500) r->unsure = false;
        else if (http != 503) r->unsure = true;
        break;
    case TIOHermesEventBroken:
        r->unsure = true;
        break;
    case TIOHermesEventNoLink:
        break;
    case TIOHermesEventTick:
        if (now >= r->startedAt + r->rules.findWithin) return End(r, 0, TIOHermesNoProblem);
        if (r->open) {
            if (now < r->lastByte + 2 * r->rules.silent) return Only(0);
            r->unsure = true;
            Later(r, now);
            return Only(TIOHermesCloseRequest);
        }
        if (now < r->nextAt) return Only(0);
        Opened(r, now);
        return Only(TIOHermesSendStart);
    default:
        return Only(0);
    }
    r->open = false;
    if (!r->unsure) return End(r, 0, TIOHermesNoProblem);
    Later(r, now);
    return Only(0);
}

// The same start with the same key each time, so Hermes works on the question once however often it arrives.
static TIOHermesStep Waiting(TIOHermesRun *r, TIOHermesEvent e, double now, int http, double wait) {
    switch (e) {
    case TIOHermesEventAccepted:
        r->phase = TIOHermesAway;
        r->startedAt = now;       // the day that Hermes keeps the state begins here
        r->tries = 0;
        Later(r, now);
        return Only(TIOHermesKeep);
    case TIOHermesEventRefused:
        r->open = false;
        // Only a refusal of the question itself ends it. A key, an address or something in between can still be set right.
        if (http == 400 || http == 409 || http == 413 || http == 422) return End(r, TIOHermesNotifyProblem, TIOHermesRejected);
        r->last = http == 401 || http == 403 ? TIOHermesBadToken : http == 429 ? TIOHermesBusy : http >= 500 ? TIOHermesDown : TIOHermesNotHermes;
        if (http == 429) r->unsure = false;
        else if (http >= 500 && http != 503) r->unsure = true;
        Later(r, now);
        if (wait > 0 && r->nextAt < now + wait) r->nextAt = now + wait;
        return Only(TIOHermesKeep);
    case TIOHermesEventBroken:
        r->unsure = true;
        // fall through
    case TIOHermesEventNoLink:
        r->last = TIOHermesNoConnection;
        Later(r, now);
        return Only(TIOHermesKeep);
    case TIOHermesEventStop: return End(r, 0, TIOHermesNoProblem);
    case TIOHermesEventLink:
        if (r->open) return Only(0);
        r->nextAt = now;
        r->tries = 0;
        // fall through
    case TIOHermesEventTick:
        if (now >= r->startedAt + r->rules.forgetAfter) return End(r, TIOHermesNotifyProblem, TIOHermesUnsent);
        if (r->open) {
            if (now < r->lastByte + 2 * r->rules.silent) return Only(0);
            r->unsure = true;
            Later(r, now);
            return Only(TIOHermesCloseRequest | TIOHermesKeep);
        }
        if (now < r->nextAt) return Only(0);
        if (!r->rules.mayLeave) {
            r->nextAt = now + r->rules.waitFirst;
            return Only(0);
        }
        Opened(r, now);
        return Only(TIOHermesSendStart | TIOHermesKeep);
    default:
        return Only(0);
    }
}

static TIOHermesStep Stopping(TIOHermesRun *r, TIOHermesEvent e, double now, int http) {
    switch (e) {
    case TIOHermesEventStopTaken:
        r->open = false;
        return End(r, 0, TIOHermesNoProblem);
    case TIOHermesEventRefused:
        r->open = false;
        if (http == 404) return End(r, 0, TIOHermesNoProblem);
        if (http == 401 || http == 403) return End(r, TIOHermesNotifyProblem, TIOHermesNotStopped);
        // Also 409: the run works in a part of Hermes that this request did not reach.
        // fall through
    case TIOHermesEventBroken:
    case TIOHermesEventNoLink:
        Later(r, now);
        return Only(0);
    case TIOHermesEventTick:
        if (now >= r->startedAt + r->rules.forgetAfter) return End(r, TIOHermesNotifyProblem, TIOHermesNotStopped);
        if (r->open) {
            if (now < r->lastByte + r->rules.silent) return Only(0);
            Later(r, now);
            return Only(TIOHermesCloseRequest);
        }
        if (now < r->nextAt) return Only(0);
        Opened(r, now);
        return Only(TIOHermesPostStop);
    default:
        return Only(0);
    }
}

// Streaming and Away: the run exists on the server.
static TIOHermesStep Running(TIOHermesRun *r, TIOHermesEvent e, double now, int code) {
    bool away = r->phase == TIOHermesAway;
    switch (e) {
    case TIOHermesEventDone: return EndWith(r, TIOHermesNoProblem);
    case TIOHermesEventFailed: return EndWith(r, TIOHermesRunFailed);
    case TIOHermesEventCancelled: return EndWith(r, TIOHermesRunStopped);
    case TIOHermesEventInterrupted: return EndWith(r, TIOHermesRestarted);
    case TIOHermesEventStop: return StopRun(r, now, 0, TIOHermesNoProblem);
    case TIOHermesEventRefused:
        r->open = false;
        if (code == 401 || code == 403) return EndWith(r, TIOHermesBadToken);
        if (code == 404) {
            // The stream of a run lives about five minutes without a reader, its state a day.
            if (away || r->stateOnly) return EndWith(r, TIOHermesLost);
            r->stateOnly = true;
            Opened(r, now);
            return Only(TIOHermesAskState);
        }
        Later(r, now);
        return Only(0);
    case TIOHermesEventBroken:
    case TIOHermesEventNoLink:
        Later(r, now);
        return Only(0);
    case TIOHermesEventActivity:
        r->lastByte = now;
        r->tries = 0;
        return Only(0);
    case TIOHermesEventText:
        r->lastByte = now;
        r->tries = 0;
        if (!away) {r->lastText = now;r->hasText = true;}
        return Only(0);
    case TIOHermesEventRunning:
        r->needsOK = false;
        Later(r, now);
        return Only(0);
    case TIOHermesEventNeedsOK: {
        // It leaves even when mayLeave is false: the run waits for the wearer, who cannot answer it on the glasses.
        // A question that ran out stays in the state, so only its number tells the next one from it.
        bool asked = code ? code == r->question : r->needsOK;
        r->needsOK = true;
        r->question = code;
        if (!away) return Leave(r, now, TIOHermesShowNeedsOK | TIOHermesNotifyNeedsOK);
        Later(r, now);
        return Only(asked ? 0 : TIOHermesNotifyNeedsOK);
    }
    case TIOHermesEventOKAnswered:
        r->needsOK = false;
        r->tries = 0;
        if (!r->open) r->nextAt = now + r->rules.pollFirst;
        return Only(0);
    case TIOHermesEventTick:
        break;
    default:
        return Only(0);
    }
    if (now >= r->startedAt + r->rules.forgetAfter) return EndWith(r, TIOHermesLost);
    if (!away && (now >= r->lastText + r->rules.leaveAfter || now >= r->startedAt + r->rules.longest)) {
        if (!r->rules.mayLeave) return StopRun(r, now, TIOHermesShowProblem, TIOHermesTooMany);
        // tries counts the failures since the last sign of life.
        return Leave(r, now, r->tries && !r->stateOnly ? TIOHermesShowLaterNoLink : TIOHermesShowLater);
    }
    unsigned actions = 0;
    if (!away && !r->hasText && !r->noted && now >= r->startedAt + r->rules.noteAfter) {
        r->noted = true;
        actions |= TIOHermesShowWorking;
    }
    if (r->open && now >= r->lastByte + r->rules.silent) {
        actions |= TIOHermesCloseRequest;
        Later(r, now);
    }
    if (!r->open && now >= r->nextAt) {
        Opened(r, now);
        actions |= away || r->stateOnly ? TIOHermesAskState : TIOHermesOpenStream;
    }
    return Only(actions);
}

TIOHermesStep TIOHermesTake(TIOHermesRun *r, TIOHermesEvent e, double now, int code, double wait) {
    switch (r->phase) {
    case TIOHermesNew:
        if (e == TIOHermesEventStop) return End(r, 0, TIOHermesNoProblem);
        if (e != TIOHermesEventStart) return Only(0);
        r->phase = TIOHermesStarting;
        r->startedAt = r->lastText = now;
        Opened(r, now);
        return Only(TIOHermesSendStart);
    case TIOHermesStarting: return Starting(r, e, now, code, wait);
    case TIOHermesStreaming:
    case TIOHermesAway: return Running(r, e, now, code);
    case TIOHermesDropping: return Dropping(r, e, now, code);
    case TIOHermesStopping: return Stopping(r, e, now, code);
    case TIOHermesWaiting: return Waiting(r, e, now, code, wait);
    case TIOHermesEnded: break;
    }
    return Only(0);
}

static double Earlier(double a, double b) {return a < b ? a : b;}

double TIOHermesNextTick(const TIOHermesRun *r) {
    double at;
    switch (r->phase) {
    case TIOHermesStarting:
        at = r->startedAt + r->rules.startWithin;
        return r->open ? at : Earlier(at, r->nextAt);
    case TIOHermesDropping:
        return Earlier(r->startedAt + r->rules.findWithin, r->open ? r->lastByte + 2 * r->rules.silent : r->nextAt);
    case TIOHermesWaiting:
        return Earlier(r->startedAt + r->rules.forgetAfter, r->open ? r->lastByte + 2 * r->rules.silent : r->nextAt);
    case TIOHermesStreaming:
        at = Earlier(r->lastText + r->rules.leaveAfter, r->startedAt + r->rules.longest);
        if (!r->hasText && !r->noted) at = Earlier(at, r->startedAt + r->rules.noteAfter);
        break;
    case TIOHermesAway:
    case TIOHermesStopping:
        at = r->startedAt + r->rules.forgetAfter;
        break;
    default:
        return 0;
    }
    return Earlier(at, r->open ? r->lastByte + r->rules.silent : r->nextAt);
}
