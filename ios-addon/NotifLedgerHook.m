#import "NotifLedgerHook.h"
#import "ProtocolContext.h"
// See NotifLedgerHook.h. Observe-only: nothing here sends to the glasses or holds an event back.

static TIONotifLedger *Shared;
static TIOProtocolLink LastLink = TIOProtocolLinkUnknown;

static NSDate *Since;
NSDate *TIONotifLedgerCountingSince(void) { return Since ?: (Since = [NSDate date]); }

static void LinkChanged(void) {
    TIOProtocolLink now = TIOProtocolLinkState();
    if (now == TIOProtocolLinkUp && LastLink != TIOProtocolLinkUp) [Shared linkUp];
    LastLink = now;
}

TIONotifLedger *TIONotifLedgerShared(void) {
    if (!Shared) {
        Shared = [TIONotifLedger new];
        [NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(__unused NSNotification *n) { LinkChanged(); }];
        LinkChanged();
    }
    return Shared;
}

void TIONotifLedgerObserveEvent(NSDictionary *event) {
    NSDictionary *m = [event isKindOfClass:NSDictionary.class] ? event[@"message"] : nil;
    if (![m isKindOfClass:NSDictionary.class] || ![m[@"businessId"] isEqual:@21]) return;
    NSData *payload = [m[@"payload"] isKindOfClass:NSData.class] ? m[@"payload"] : nil;
    if (!payload) return;
    [TIONotifLedgerShared() noteBusiness:21 payload:payload at:[NSDate date]];
}
