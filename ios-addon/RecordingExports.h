#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// Only the official app's generated audio-share directory, never other apps.
FOUNDATION_EXPORT NSArray<NSDictionary *> *TIOPreparedAudioFiles(NSURL *home);
FOUNDATION_EXPORT NSURL * _Nullable TIOAudioShareCopy(NSURL *home, NSURL *source, NSError **error);
FOUNDATION_EXPORT NSURL * _Nullable TIOMarkdownShareFile(NSURL *home, NSString *title, NSString *text, NSError **error);
// The two above make each copy in a folder of its own. This removes the folder of one that was shared; any other file is left alone.
FOUNDATION_EXPORT void TIORemoveShareCopy(NSURL *home, NSURL *copy);
// The same for every copy older than a day, which no share uses any more.
FOUNDATION_EXPORT void TIOClearOldShareCopies(NSURL *home);
NS_ASSUME_NONNULL_END
