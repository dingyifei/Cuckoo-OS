#import <Foundation/Foundation.h>
/* The caption messages (business 19) that our caption page sends and takes. No other file that we build holds these values, so a
 * change needs only this file and the literals in its tests. The setup's values were seen on 1.0.3.15; nothing here is
 * confirmed on glasses with 1.0.7.22. When the lens shows nothing, look at the setup first: texts and the exit have an effect only
 * once the setup has opened the screen.
 * Not here: what stands around a setup in message 7 (scope "temporary", force NO): RestoreContext and TIOSubtitleObserveCall in
 * SubtitleHUD.m, startWithPreview in SubtitleHUDCore.m. */

/* Caption audio from the glasses: 0x04, or 0x0e while a runtime session of 1.0.7.22 is on. Both count on every firmware:
 * a real session has started and ours must go. */
static inline BOOL TIOCaptionIsAudio(NSDictionary *envelope){
    return [envelope[@"type"] isEqual:@0x04]||[envelope[@"type"] isEqual:@0x0e];
}
/* The answer (type 8) to a setup: code 1 or 2 is a yes, any other code a refusal. A refused setup is
 * mended in the setup for 1.0.37 below, not here, unless the screen did open and the glasses' log calls that code a success. */
static inline BOOL TIOCaptionAckAccepted(NSDictionary *json){
    id code=json[@"code"];
    return [code isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)code)!=CFBooleanGetTypeID()&&([code isEqual:@1]||[code isEqual:@2]);
}
/* One text on the lens (type 5). */
static inline NSDictionary *TIOCaptionTextBody(NSString *sid,NSString *text){
    return @{@"sid":sid,@"mode":@3,@"status":@0,@"content":@{@"source_transcript":text}};
}
/* The exit (type 3). */
static inline NSDictionary *TIOCaptionExitBody(NSString *sid){
    return @{@"sid":sid,@"reason_code":@10,@"text":@""};
}
/* RayNeo's own exit counts as the end of its preview only in exactly that form. json has a sid (TIOSubtitleStopContract). */
static inline BOOL TIOCaptionIsExit(NSDictionary *json){return [json isEqual:TIOCaptionExitBody(json[@"sid"])];}
/* The setup our page starts with (type 7) while none was learned from RayNeo's own preview; a row for each RayNeo app, so that
 * a change for one leaves the other alone. Only the six keys that TIOProtocolSanitize keeps: a further key or a new position
 * word must be let through there as well. Values: seen on 1.0.3.15. Not a promise for other glasses: every session waits for the
 * answer (type 8), and glasses that refuse this row, or accept it without any change of the screen, need another one. */
static inline NSDictionary *TIOCaptionDefaultSetup(NSString *appVersion){
    if([appVersion isEqual:@"1.0.37"])return @{@"font_size":@2,@"content_width":@100,@"max_lines":@5,@"position":@"center",@"is_display":@YES,@"straight_view":@"original"};
    return nil;
}
/* Messages that tell whether RayNeo's own captions have the lens. inbound: the message came from the glasses.
 * Quiet: the tutorial question 0xA1 and its answer 0xA2, which RayNeo's home page exchanges by itself.
 * Tutorial: 0xA3 starts or moves the caption tutorial and 0xA4 answers it, both ways, perhaps without a sid.
 * Session: 1 and 2 from the glasses, with any code: a session of RayNeo's, or its handover to the tutorial (code 65).
 * If our own preview made the glasses send 0xa3, 0xa4, 0x01 or 0x02, the page would end every session of ours. Other types
 * change nothing. */
typedef NS_ENUM(NSInteger,TIOCaptionFrame){TIOCaptionFrameOther,TIOCaptionFrameQuiet,TIOCaptionFrameTutorial,TIOCaptionFrameSession};
static inline TIOCaptionFrame TIOCaptionFrameKind(NSDictionary *envelope,BOOL inbound){
    switch([envelope[@"type"] unsignedLongLongValue]){
        case 0xA1:case 0xA2:return TIOCaptionFrameQuiet;
        case 0xA3:case 0xA4:return TIOCaptionFrameTutorial;
        case 1:case 2:return inbound?TIOCaptionFrameSession:TIOCaptionFrameOther;
        default:return TIOCaptionFrameOther;
    }
}
