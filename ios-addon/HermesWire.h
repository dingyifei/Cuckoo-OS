// What goes to Hermes' Runs API and what comes back, without any network: the address and key rules, the request body,
// the event stream, the state answer, and joining streamed text into one answer that only ever grows (the glasses'
// reply path takes additions, TIOAppendDelta, never a rewrite). HermesTurn.h decides when anything is sent.
#import <Foundation/Foundation.h>
#include "HermesTurn.h"

NS_ASSUME_NONNULL_BEGIN
// https, a host, no login, query or fragment, and no path or /p/<profile>. Returned without a slash at the end.
FOUNDATION_EXPORT NSURL * _Nullable TIOHermesBase(NSString *input);
// 32 to 256 characters of A-Z a-z 0-9 - _ (Hermes itself refuses to start with fewer than 16).
FOUNDATION_EXPORT BOOL TIOHermesKeyValid(NSString *key);
// The id goes into addresses, so only run_ and 32 small hex digits pass.
FOUNDATION_EXPORT BOOL TIOHermesRunIDValid(id _Nullable value);
// part: nil for the state, or @"events", @"stop", @"approval".
FOUNDATION_EXPORT NSURL *TIOHermesRunURL(NSURL *base, NSString *runID, NSString * _Nullable part);
// Hermes refuses a known key with another body, so a start that may have arrived is sent again with the same bytes.
// It says when the question was asked and, for a kept one, when it was sent (nil: at once): Hermes tells its model no time.
FOUNDATION_EXPORT NSData * _Nullable TIOHermesStartBody(NSString *question, NSDate *asked, NSDate * _Nullable sent);
// The question in such a body; nil when there is none.
FOUNDATION_EXPORT NSString * _Nullable TIOHermesBodyQuestion(NSData *body);
// once or deny. Hermes also knows "session" and "always"; the phone never sends those.
FOUNDATION_EXPORT NSData *TIOHermesApprovalBody(BOOL allow, NSString * _Nullable requestID);
FOUNDATION_EXPORT NSString * _Nullable TIOHermesAcceptedRunID(NSData *body);
// GET /v1/capabilities: whether this Hermes has what the client uses. The four names were read in Hermes' source; where in
// the answer they stand was not, so they count at the top and under "features", as true or as an object with supported.
FOUNDATION_EXPORT BOOL TIOHermesCapable(NSData *body);

// The string key of a problem's line.
FOUNDATION_EXPORT NSString *TIOHermesProblemKey(TIOHermesProblem problem);

// One thing that happened to a run, from the stream or from a state answer.
@interface TIOHermesNews : NSObject
@property(nonatomic) TIOHermesEvent event;
@property(nonatomic,copy,nullable) NSString *text;       // Text: the new piece. Done: the whole final answer. Failed: what there is of one
@property(nonatomic) BOOL boundary;                      // the next piece starts a new part of the answer
@property(nonatomic,copy,nullable) NSString *requestID;  // NeedsOK
@property(nonatomic) int question;                       // NeedsOK: a number made from requestID, for TIOHermesTake; 0 without one
@property(nonatomic,copy,nullable) NSString *command;    // NeedsOK: what Hermes wants to run. For a tool it is only its name,
@property(nonatomic,copy,nullable) NSString *detail;     // and this says the rest, or why Hermes asks. Show both
@end

// The state answer (GET /v1/runs/{id}); nil when it is not one for this run.
FOUNDATION_EXPORT TIOHermesNews * _Nullable TIOHermesState(NSData *body, NSString *runID);

// Bounded reader of /v1/runs/{id}/events. Use one per run and call newConnection before each join.
@interface TIOHermesStream : NSObject
- (instancetype)initWithRunID:(NSString *)runID;
@property(nonatomic,readonly) NSInteger lastSeq;         // for Last-Event-ID; -1 before the first event
@property(nonatomic,readonly) BOOL failed;               // not an event stream, or over the limits
- (void)newConnection;
// What the bytes brought. Anything readable gives at least an Activity; a failed stream gives nil.
- (nullable NSArray<TIOHermesNews *> *)append:(NSData *)data;
@end

// The answer. shown only grows: it is what the glasses have, or may have, on them, our own lines included. History takes
// full; notifications and the list of the last answers take result.
@interface TIOHermesAnswer : NSObject
- (instancetype)initWithLimit:(NSUInteger)limit;         // characters of the answer on the glasses; 0 for no limit
@property(nonatomic,readonly) NSString *shown;
@property(nonatomic,readonly) NSString *full;            // for the phone, without the limit and without our own lines
@property(nonatomic,readonly) NSString *result;          // the final answer without what was said on the way to it; full while there is none
@property(nonatomic,readonly) BOOL cut;                  // the limit was reached; the answer in shown ends with …
- (void)take:(TIOHermesNews *)news;
- (void)note:(NSString *)line;                           // a line of ours (working, later, a problem), on a line of its own
@end
NS_ASSUME_NONNULL_END
