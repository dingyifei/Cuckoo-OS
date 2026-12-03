#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
/* The Recordings page (RecordingExportsUI.m), opened by Home's Recordings tile: one page with the segments Audio (the
 * audio files the RayNeo app prepared for sharing), Text (a TXT or MD file to share as Markdown or clean up) and Lifelog
 * (the saved Lifelog text and the Lifelog audio saving switch with its saved files). */
FOUNDATION_EXPORT UIViewController *TIORecordingsController(void);
/* How many files the page's Audio list has, read off the main queue from the same folder (no glasses, no network); done
 * runs on the main queue. Home's Recordings tile shows it. */
FOUNDATION_EXPORT void TIORecordingsCountAudio(void (^done)(NSUInteger count));
/* The cleanup editor (RecordingTextUI.m) with text in it: the action Clean up on a text item. The editor and its model
 * call are the ones the separate Transcript cleanup row used to open. */
FOUNDATION_EXPORT UIViewController *TIORecordingCleanupController(NSString *_Nullable text);
/* The saved Lifelog text (RecordingTextUI.m), read off the main queue: shared as a Markdown copy, or with cleanup opened in
 * the editor. When nothing is saved yet it says how to start saving. */
FOUNDATION_EXPORT void TIOLifelogTextRun(UIViewController *from, BOOL cleanup);
NS_ASSUME_NONNULL_END
