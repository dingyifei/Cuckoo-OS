#import "GlassesLogGate.h"
#import "GlassesLogContract.h"

static const NSUInteger kKnownMax = 32;
// A round closed with no ACK at all may still get its late answer: the device's next ACK within this window. The
// glasses send ACK 0 before they build the archive, so a real late answer comes well inside it.
static const NSTimeInterval kOrphanWindow = 300;

@implementation TIOGlassesLogGate {
    NSString *_device, *_task;
    BOOL _open, _answered;
    NSTimeInterval _orphanUntil;               // 0: none
    NSMutableOrderedSet<NSString *> *_known;   // oldest first
    NSDictionary *_early;
}

- (instancetype)initWithSnapshot:(NSDictionary *)s {
    if ((self = [super init])) {
        _known = [NSMutableOrderedSet new];
        if ([s isKindOfClass:NSDictionary.class] && [s[@"device"] isKindOfClass:NSString.class] && [s[@"device"] length]) {
            _device = [s[@"device"] copy];
            _task = TIOGlassesLogTaskID(s[@"task"]);
            _open = [s[@"open"] isEqual:@YES];
            _answered = [s[@"answered"] isEqual:@YES] || _task;
            _orphanUntil = [s[@"orphanUntil"] isKindOfClass:NSNumber.class] ? [s[@"orphanUntil"] doubleValue] : 0;
            if ([s[@"known"] isKindOfClass:NSArray.class])
                for (id t in s[@"known"]) { NSString *c = TIOGlassesLogTaskID(t); if (c) [self remember:c]; }
            if (_task) [self remember:_task];
        }
    }
    return self;
}

// Newest last; past the cap the oldest task that is not this round's goes.
- (void)remember:(NSString *)task {
    if (!task.length) return;
    [_known removeObject:task];
    [_known addObject:task];
    while (_known.count > kKnownMax) {
        NSUInteger drop = [_known.firstObject isEqual:_task] ? 1 : 0;
        [_known removeObjectAtIndex:drop];
    }
}

- (NSDictionary *)state:(BOOL)open device:(NSString *)device task:(NSString *)task answered:(BOOL)answered orphanUntil:(NSTimeInterval)until {
    return @{@"device": device, @"open": @(open), @"task": task ?: @"", @"answered": @(answered), @"orphanUntil": @(until), @"known": _known.array};
}

- (BOOL)beginForDevice:(NSString *)device persist:(BOOL (^)(NSDictionary *))persist {
    @synchronized(self) {
        if (_open || ![device isKindOfClass:NSString.class] || !device.length || !persist) return NO;
        if (!persist([self state:YES device:device task:nil answered:NO orphanUntil:0])) return NO;
        _device = [device copy]; _open = YES; _task = nil; _answered = NO; _orphanUntil = 0; _early = nil;
        return YES;
    }
}

- (BOOL)closeWithPersist:(BOOL (^)(NSDictionary *))persist { return [self closeAt:NSDate.date.timeIntervalSince1970 persist:persist]; }

- (BOOL)closeAt:(NSTimeInterval)now persist:(BOOL (^)(NSDictionary *))persist {
    @synchronized(self) {
        if (!_open || !persist) return NO;
        NSString *held = TIOGlassesLogTaskID(_early[@"taskId"]);
        if (held) [self remember:held];
        // A busy or failed ACK is the round's whole answer; only a round with no ACK may still get one.
        NSTimeInterval until = _answered ? 0 : now + kOrphanWindow;
        if (!persist([self state:NO device:_device task:_task answered:_answered orphanUntil:until])) { if (held) [_known removeObject:held]; return NO; }
        _open = NO; _orphanUntil = until; _early = nil;
        return YES;
    }
}

- (BOOL)stockRequestForDevice:(NSString *)device persist:(BOOL (^)(NSDictionary *))persist {
    @synchronized(self) {
        if (_open || !_orphanUntil || ![_device isEqual:device] || !persist) return NO;
        if (!persist([self state:NO device:_device task:_task answered:_answered orphanUntil:0])) return NO;
        _orphanUntil = 0;
        return YES;
    }
}

- (BOOL)ownsRequestForDevice:(NSString *)device { @synchronized(self) { return _open && [_device isEqual:device]; } }
- (BOOL)roundOpen { @synchronized(self) { return _open; } }

- (NSDictionary *)snapshot {
    @synchronized(self) { return _device ? [self state:_open device:_device task:_task answered:_answered orphanUntil:_orphanUntil] : @{}; }
}

- (NSDictionary *)accept:(NSDictionary *)event { return [self accept:event at:NSDate.date.timeIntervalSince1970]; }

- (NSDictionary *)accept:(NSDictionary *)event at:(NSTimeInterval)now {
    @synchronized(self) {
        NSDictionary *no = @{@"consume": @NO};
        if (!_device || ![event isKindOfClass:NSDictionary.class]) return no;
        NSDictionary *ack = TIOGlassesLogAck(event, _device);
        if (ack) {
            NSString *t = ack[@"taskID"];
            if (_open) {
                if (t.length && _task && ![_task isEqual:t]) return @{@"consume": @YES, ([_known containsObject:t] ? @"retired" : @"mismatch"): @YES};
                if (t.length && !_task && [_known containsObject:t]) return @{@"consume": @YES, @"retired": @YES};
                if (t.length && !_task) { _task = t; [self remember:t]; }
                _answered = YES;
                NSMutableDictionary *r = [@{@"consume": @YES, @"ack": ack} mutableCopy];
                if (_task && _early) {
                    NSDictionary *c = TIOGlassesLogFile(_early, _device, _task);
                    if (c) { r[@"candidate"] = c; _open = NO; }
                    else { [self remember:TIOGlassesLogTaskID(_early[@"taskId"])]; r[@"mismatch"] = @YES; }
                    _early = nil;
                }
                return r;
            }
            if (_orphanUntil) {
                // A clock set back must not stretch the window.
                BOOL live = now < _orphanUntil && _orphanUntil - now <= kOrphanWindow;
                _orphanUntil = 0;
                if (live) { [self remember:t]; return @{@"consume": @YES, @"retired": @YES}; }
            }
            if (t.length && [_known containsObject:t]) return @{@"consume": @YES, @"retired": @YES};
            return no;
        }
        NSString *type = event[@"eventType"];
        id d = event[@"device"];
        if (![type isKindOfClass:NSString.class] || ![type hasPrefix:@"fileShare"]) return no;
        if (![d isKindOfClass:NSDictionary.class] || ![d[@"id"] isEqual:_device] || ![event[@"role"] isEqual:@"receiver"]) return no;
        NSString *task = TIOGlassesLogTaskID(event[@"taskId"]);
        if (!task) return no;
        if (_open && _task && [task isEqual:_task]) {
            if ([type isEqual:@"fileShareSuccess"]) {
                NSDictionary *c = TIOGlassesLogFile(event, _device, _task);
                if (!c) return @{@"consume": @YES, @"mismatch": @YES};
                _open = NO;
                return @{@"consume": @YES, @"candidate": c};
            }
            if ([type isEqual:@"fileShareFailed"]) return @{@"consume": @YES, @"failed": @YES};
            return @{@"consume": @YES};   // start, progress
        }
        if ([_known containsObject:task]) return @{@"consume": @YES, @"retired": @YES};
        // An archive before the ACK: held, never accepted until the ACK names its task.
        if (_open && !_task && [type isEqual:@"fileShareSuccess"] && TIOGlassesLogFile(event, _device, task)) {
            if (_early) { [self remember:task]; return @{@"consume": @YES, @"mismatch": @YES}; }
            _early = [event copy];   // its task becomes known only once the ACK decides
            return @{@"consume": @YES, @"awaitingAck": @YES};
        }
        return no;
    }
}
@end
