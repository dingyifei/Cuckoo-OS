#import <Foundation/Foundation.h>
#import "NotifLedger.h"
// The app's one notification ledger (NotifLedger.h), fed from the glasses channel. Main thread only.
// The ledger is made at the first call. A new link generation starts each time the stock app's link state
// (ProtocolContext.h TIOProtocolLinkState) goes to up, and once at creation when the link is already up.
FOUNDATION_EXPORT TIONotifLedger *TIONotifLedgerShared(void);
// A decoded messageReceived event (GlassesChannelHook.m, payload already NSData). Reads business 21 only; never
// changes or consumes the event.
FOUNDATION_EXPORT void TIONotifLedgerObserveEvent(NSDictionary *event);
