#import <Foundation/Foundation.h>
/* What check E4 of C41 and the first recording with RayNeo AI 1.0.37 decide about caption messages (business 19). No other
 * file that we build holds these values, so a result changes this file and the literals in its tests. Nothing here was seen on the
 * glasses with 1.0.7.22 yet. E4's picture parts ("by texts", "by the stop") say something only once the screen opened: a "yes" at
 * "screen changed by the start" or at any text. All "no": leave text and exit alone and look at the setup. "not known": no result.
 * Not here: what stands around a setup in message 7 (scope "temporary", force NO): RestoreContext and TIOSubtitleObserveCall in
 * SubtitleHUD.m, startWithPreview in SubtitleHUDCore.m. */

/* Caption audio from the glasses: 0x04, or 0x0e while a runtime session of 1.0.7.22 is on. Both count on every firmware:
 * a real session has started and ours must go. E4, "Audio messages": whatever it says, both stay. */
static inline BOOL TIOCaptionIsAudio(NSDictionary *envelope){
    return [envelope[@"type"] isEqual:@0x04]||[envelope[@"type"] isEqual:@0x0e];
}
/* The answer (type 8) to a setup: code 1 or 2 is a yes. E4, "type 8 answer": another code is a refusal and changes the
 * default setup, not this list, unless the screen did open and the glasses' log calls that code a success. */
static inline BOOL TIOCaptionAckAccepted(NSDictionary *json){
    id code=json[@"code"];
    return [code isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)code)!=CFBooleanGetTypeID()&&([code isEqual:@1]||[code isEqual:@2]);
}
/* One text on the lens (type 5). E4, "by texts 1, 2, 3": a "no", or texts that pile up, changes this. */
static inline NSDictionary *TIOCaptionTextBody(NSString *sid,NSString *text){
    return @{@"sid":sid,@"mode":@3,@"status":@0,@"content":@{@"source_transcript":text}};
}
/* The exit (type 3). E4, "Stop message taken as the end of the preview" or "by the stop": "no such line" or "no" changes it. */
static inline NSDictionary *TIOCaptionExitBody(NSString *sid){
    return @{@"sid":sid,@"reason_code":@10,@"text":@""};
}
/* RayNeo's own exit counts as the end of its preview only in exactly that form. json has a sid (TIOSubtitleStopContract). */
static inline BOOL TIOCaptionIsExit(NSDictionary *json){return [json isEqual:TIOCaptionExitBody(json[@"sid"])];}
