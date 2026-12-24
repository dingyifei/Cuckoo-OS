#import <Foundation/Foundation.h>
#include "dump_codec.h"
/* Developer > Glasses screenshot, the phone side without UIKit (docs/screenshot-design.md). It asks the glasses for a picture of what
 * they draw, takes the one file that follows, and keeps the last picture in one private folder.
 *
 * Every try starts with a tap, or 5 seconds after one. Nothing is sent on a connection or a launch, and a try that failed is never
 * repeated by itself. Main thread only, but TIOGlassesShotOwnsFile.
 *
 * The folder: last.png, last.bin (the file as it came) and last.json. last.json is written last, after every try, a failed one too: its
 * "at" and "result" are of the last try, and "picture", when it is there, describes the two other files with a time of its own. A
 * failed try leaves an earlier picture as it is. A picture goes with the next one, with remove, and after 24 hours. */
NS_ASSUME_NONNULL_BEGIN
typedef NS_ENUM(NSInteger,TIOGlassesShotState){TIOGlassesShotIdle,TIOGlassesShotCounting,TIOGlassesShotAsking,TIOGlassesShotReceiving};
extern NSString *const TIOGlassesShotOK;   /* "ok", the result of a try that brought a picture; every other result is the end of a Localization key, shot.problem.<result> */
/* An answer to a screenshot, or its END. The flash copy's messages have the same form (TIOFlashDumpIsReply is YES for these too), so the
 * screenshot is asked first. Any thread. */
BOOL TIOGlassesShotIsReply(NSDictionary *event);
/* A file event of a screenshot: by the region in its name, which no flash copy uses, or by the number of the last request. Any thread. */
BOOL TIOGlassesShotOwnsFile(NSDictionary *event);
/* 540 x 220 grey PNG of a whole file, nil when the file is not one: every pixel's value times 17. */
NSData *_Nullable TIOGlassesShotPNG(NSData *file);

@interface TIOGlassesShotPicture:NSObject
@property(nonatomic,readonly) NSDate *at;
@property(nonatomic,readonly) TDDShotHead head;
@property(nonatomic,readonly) NSData *png;
@property(nonatomic,readonly) BOOL black;                              /* not one lit pixel */
@end

@interface TIOGlassesShot:NSObject
@property(nonatomic,copy) NSString *_Nullable (^peer)(void);          /* the connected glasses' id, nil while they are away */
@property(nonatomic,copy) BOOL (^allowed)(void);                      /* the app is not in the background */
@property(nonatomic,copy) BOOL (^installing)(void);                   /* a firmware install was authorized or sent since the app started */
@property(nonatomic,copy) BOOL (^copying)(void);                      /* a flash copy or the installer check runs */
@property(nonatomic,copy) uint32_t (^caps)(void);                     /* 0 while unknown */
@property(nonatomic,copy) BOOL (^send)(NSData *carrier,NSString *peer);   /* business 15, to these glasses only */
@property(nonatomic,copy) NSTimeInterval (^clock)(void);              /* monotonic */
@property(nonatomic,copy) NSDate *(^wall)(void);
@property(nonatomic,copy,nullable) void (^changed)(void);
@property(nonatomic,copy,nullable) void (^ended)(NSDictionary<NSString *,id> *fields);   /* a try is over: result, eye, seconds, tries. Never the picture */
/* directory: the screenshot's private folder; what is left there of an earlier launch is looked at now, and what is too old goes.
   sandbox: the folder the stock receiver's files must lie in. */
- (instancetype)initWithDirectory:(NSURL *)directory sandbox:(NSURL *)sandbox;
@property(nonatomic,readonly) TIOGlassesShotState state;
@property(nonatomic,readonly) BOOL running;                           /* counting, asking or receiving */
@property(nonatomic) unsigned eye;                                    /* TDD_EYE_LEFT (the default) or TDD_EYE_RIGHT, for the next try */
@property(nonatomic,readonly) unsigned secondsLeft;                   /* while counting: 5 to 1 */
@property(nonatomic,readonly,nullable) NSString *problem;             /* why the last try brought no picture; nil after one that did */
@property(nonatomic,readonly,nullable) TIOGlassesShotPicture *picture;    /* the last one there is; not the last try's while running or with a problem */
@property(nonatomic,readonly,nullable) NSURL *file;                   /* last.png, while there is a picture */
- (NSString *_Nullable)refusal;                                       /* why no try may start now, nil when one may; the form of a result */
- (BOOL)take;                                                         /* a tap. NO when it could not start; that is a failed try too, unless one runs */
- (BOOL)takeLater;                                                    /* the same, 5 seconds from now */
- (void)cancel;                                                       /* a tap, the page closed, or the app left the front */
- (void)linkDown;
- (void)tick;                                                         /* a few times a second while running */
- (void)expire;                                                       /* what is older than 24 hours goes; not while running. A picture that is not too old costs no look at the files */
- (BOOL)remove;                                                       /* a confirmed tap; not while running */
- (BOOL)consume:(NSDictionary *)event;                                /* YES: it was a screenshot's answer */
- (void)fileEvent:(NSDictionary *)event;                              /* a file event that TIOGlassesShotOwnsFile took */
@end
NS_ASSUME_NONNULL_END
