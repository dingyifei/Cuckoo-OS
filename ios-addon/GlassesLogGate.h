#import <Foundation/Foundation.h>
// Which glasses log task (business 11 "log task") events belong to the crash record fetch, decided before Flutter
// sees them. Pure and serialized internally; the caller persists the snapshot (the persist blocks run before the gate
// changes, and a NO leaves it as it was).
//
// A round opens for one device, sends one request, and ends with the archive (settled) or without it (closed: the
// glasses refused or failed, the transfer failed, or nothing came in time). Every task the fetch has seen stays
// known, the newest 32 at most, so its late events never reach Flutter. A round closed before its ACK came takes the
// device's next ACK as its own and retires it.
NS_ASSUME_NONNULL_BEGIN
@interface TIOGlassesLogGate : NSObject
- (instancetype)initWithSnapshot:(nullable NSDictionary *)snapshot;
// Opens a round when none is open. NO when one is open, the device is empty, or persist fails.
- (BOOL)beginForDevice:(NSString *)device persist:(BOOL (^)(NSDictionary *next))persist;
// Ends the open round without an archive. NO when no round is open or persist fails.
- (BOOL)closeWithPersist:(BOOL (^)(NSDictionary *next))persist;
- (BOOL)ownsRequestForDevice:(NSString *)device;   // a round is open for device
- (BOOL)roundOpen;
// consume=YES: do not deliver the event to Flutter. Other keys: ack (TIOGlassesLogAck's fields, for this round's
// ACK), candidate (the archive file, once its task matches this round's ACK; the round is then settled), failed (this
// round's transfer failed), awaitingAck (an archive came before the ACK; held until the ACK names its task),
// retired (an event of an earlier task), mismatch (an event that claims this round but does not fit).
- (NSDictionary *)accept:(NSDictionary *)event;
- (NSDictionary *)snapshot;
@end
NS_ASSUME_NONNULL_END
