// One question to Hermes, from the recognised speech to the answer or to a later notification: what to send, what the
// wearer sees, when a slow answer stops holding the assistant open. Pure C: no network, no text, no clock. The host
// feeds events with a time and carries out the actions it gets back. One TIOHermesRun belongs to one question and is
// never reused, so an answer that comes late for an earlier question cannot reach a newer one.
//
// Hermes side: its Runs API. POST /v1/runs with an Idempotency-Key answers 202 and a run id at once, GET
// /v1/runs/{id}/events streams it and can be joined again after the last event number, GET /v1/runs/{id} gives the
// state, and POST /v1/runs/{id}/stop ends it. Because the start carries a key, sending it again never asks twice: it gives
// the id of the first one.
#ifndef TIO_HERMES_TURN_H
#define TIO_HERMES_TURN_H
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    TIOHermesNew = 0,
    TIOHermesStarting,           // the start is out, or waits for another try; no run id yet
    TIOHermesStreaming,          // the assistant is open on the glasses and waits for this answer
    TIOHermesAway,               // the assistant is closed or free again; the run goes on and is asked for now and then
    TIOHermesDropping,           // nobody waits for the answer, but the start may have arrived: find the run and stop it
    TIOHermesStopping,           // the run is to be stopped; the stop is sent again until Hermes has it
    TIOHermesWaiting,            // the turn is over and the question kept; the same start is sent now and then until Hermes takes it
    TIOHermesEnded,
} TIOHermesPhase;

typedef enum {
    TIOHermesEventStart = 0,     // ask
    TIOHermesEventAccepted,      // the start was answered with 202 and a run id
    TIOHermesEventRefused,       // the open request was answered with an error: code = HTTP, wait = its Retry-After or 0
    TIOHermesEventBroken,        // the open request failed or closed without the run having ended; Hermes may have got it
    TIOHermesEventNoLink,        // the open request never left: no network, no such host, no connection; code 1: the certificate was refused
    TIOHermesEventActivity,      // anything else on the stream: a keepalive, a tool that started
    TIOHermesEventText,          // answer text on the stream
    TIOHermesEventRunning,       // the state request says the run still works
    TIOHermesEventNeedsOK,       // Hermes asks for permission before a step: code = the question's number, or 0
    TIOHermesEventOKAnswered,    // the permission was given or refused on the phone
    TIOHermesEventDone,
    TIOHermesEventFailed,
    TIOHermesEventCancelled,
    TIOHermesEventInterrupted,   // Hermes was shut down or restarted in between
    TIOHermesEventStopTaken,     // the stop was answered with 200, also when the run had ended before
    TIOHermesEventStop,          // an exit word, new speech over this answer, Stop on the phone, or another assistant chosen
    TIOHermesEventLink,          // Hermes may be in reach again: a kept question goes out now
    TIOHermesEventTick,          // the time of TIOHermesNextTick has come (a late tick is fine)
} TIOHermesEvent;

// What the host does now, as bits. At most one request is open per run: an action that opens one comes only while none
// is open, or together with TIOHermesCloseRequest, which goes first.
enum {
    TIOHermesCloseRequest = 1 << 0,
    TIOHermesSendStart = 1 << 1,
    TIOHermesOpenStream = 1 << 2,    // join the stream after the last event number seen
    TIOHermesAskState = 1 << 3,
    TIOHermesPostStop = 1 << 4,      // its answer is StopTaken or Refused
    TIOHermesKeep = 1 << 5,          // store the run id, and whether the phase is Stopping, for TIOHermesRestore; in Waiting the
                                     // question, and whether it may have arrived (unsure or open), before the start goes out
    TIOHermesForget = 1 << 6,        // remove what is stored
    // On the glasses. ShowWorking leaves the turn open; each of the others ends it, and one run ends its turn once.
    TIOHermesShowWorking = 1 << 7,
    TIOHermesShowAnswerEnd = 1 << 8, // the rest of the answer, then the end
    TIOHermesShowLater = 1 << 9,     // it takes longer, the result comes as a notification
    TIOHermesShowLaterNoLink = 1 << 10, // the same while Hermes cannot be reached
    TIOHermesShowNeedsOK = 1 << 11,  // the question is on the phone
    TIOHermesShowProblem = 1 << 12,  // after a text that came with the end of the run, if there is one
    TIOHermesShowKept = 1 << 16,     // the question is sent later, and the result comes as a notification
    // As a notification, after the turn has ended.
    TIOHermesNotifyDone = 1 << 13,
    TIOHermesNotifyProblem = 1 << 14,
    TIOHermesNotifyNeedsOK = 1 << 15,
};
#define TIOHermesEndsTurn (TIOHermesShowAnswerEnd | TIOHermesShowLater | TIOHermesShowLaterNoLink | TIOHermesShowNeedsOK | TIOHermesShowProblem | TIOHermesShowKept)

typedef enum {
    TIOHermesNoProblem = 0,
    TIOHermesNoConnection,       // the start never got an answer
    TIOHermesBadToken,           // 401 or 403
    TIOHermesNotHermes,          // 404 or 405 for the start: another server, or a Hermes without runs
    TIOHermesBusy,               // 429 until the time for a start was over
    TIOHermesDown,               // 5xx until the time for a start was over
    TIOHermesRejected,           // any other answer to the start
    TIOHermesRunFailed,
    TIOHermesRunStopped,         // stopped, but not by this phone
    TIOHermesRestarted,
    TIOHermesLost,               // Hermes no longer knows the run, or a day has passed
    TIOHermesTooMany,            // it would have become one more background task than allowed; it is being stopped
    TIOHermesNotStopped,         // a stop never arrived, so the run may have gone on
    TIOHermesFull,               // no start worked, and as many questions as allowed are kept already
    TIOHermesUnsent,             // a kept question that Hermes never confirmed is given up
} TIOHermesProblem;

// Seconds. TIOHermesDefaults has the values and the reason for each.
typedef struct {
    double startWithin, findWithin, noteAfter, leaveAfter, longest, silent;
    double retryFirst, retryMost, pollFirst, pollMost, waitFirst, waitMost, forgetAfter;
    bool mayLeave;               // false: enough background tasks already. A kept question is not sent while it is false
    bool keeps, full;            // keeps: a question that can't be sent now is kept. full: no room for one more
} TIOHermesRules;
TIOHermesRules TIOHermesDefaults(void);

typedef struct {
    TIOHermesRules rules;
    TIOHermesPhase phase;
    double startedAt, lastText, lastByte;
    double nextAt;               // when no request is open: the time of the next one
    unsigned tries;              // failed or fruitless requests in a row
    bool open;                   // the start, the stream, a state request or a stop is out
    bool unsure;                 // a start without an answer may have reached Hermes
    bool stateOnly;              // the stream is gone on the server, ask for the state instead
    bool hasText, noted, needsOK;
    int question;                // the number of the last permission question
    TIOHermesProblem last;       // why the last start did not work: for the moment its time is over, and for the page in Waiting
} TIOHermesRun;

typedef struct {
    unsigned actions;
    TIOHermesProblem problem;    // with ShowProblem and NotifyProblem
} TIOHermesStep;

TIOHermesRun TIOHermesMake(TIOHermesRules rules);
// A run id found in storage after a restart of the app: age = seconds since the question. It starts in Away, or in
// Stopping when that was stored with it.
TIOHermesRun TIOHermesRestore(TIOHermesRules rules, double now, double age, bool stopping);
// A question found in storage: age as above, unsure: a start may have reached Hermes. It starts in Waiting.
TIOHermesRun TIOHermesRestoreWaiting(TIOHermesRules rules, double now, double age, bool unsure);
// code counts for Refused, NoLink and NeedsOK, wait for Refused. now never runs backwards and goes on while the phone sleeps.
TIOHermesStep TIOHermesTake(TIOHermesRun *r, TIOHermesEvent e, double now, int code, double wait);
// When a Tick is due, or 0 for none.
double TIOHermesNextTick(const TIOHermesRun *r);

#ifdef __cplusplus
}
#endif
#endif
