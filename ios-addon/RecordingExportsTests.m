#import "RecordingExports.h"
#import "TIOLanguage.h"
#include <assert.h>
int main(void){@autoreleasepool{
    NSFileManager *fm=NSFileManager.defaultManager;NSURL *home=[[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSURL *dir=[home URLByAppendingPathComponent:@"Library/Caches/venus_temp/user_synthetic/session_share"];
    assert([fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]);
    NSURL *audio=[dir URLByAppendingPathComponent:@"合成录音.mp3"],*other=[dir URLByAppendingPathComponent:@"private.txt"],*link=[dir URLByAppendingPathComponent:@"link.mp3"];
    NSData *content=[@"ID3 synthetic audio fixture" dataUsingEncoding:NSUTF8StringEncoding];
    assert([content writeToURL:audio atomically:YES]);assert([content writeToURL:other atomically:YES]);assert([fm createSymbolicLinkAtURL:link withDestinationURL:audio error:nil]);
    NSArray *rows=TIOPreparedAudioFiles(home);assert(rows.count==1);assert([rows[0][@"name"] isEqual:@"合成录音.mp3"]);
    NSError *copyError=nil;NSURL *copy=TIOAudioShareCopy(home,audio,&copyError);if(!copy)NSLog(@"Synthetic copy failed: %@ / %ld",copyError.domain,(long)copyError.code);assert(copy&&![copy isEqual:audio]);assert([[NSData dataWithContentsOfURL:copy] isEqual:content]);
    assert([[NSData dataWithContentsOfURL:audio] isEqual:content]);assert(!TIOAudioShareCopy(home,link,nil));assert(!TIOAudioShareCopy(home,other,nil));
    NSURL *md=TIOMarkdownShareFile(home,@"合成\n标题",@"**说话人1 · 00:01**\n\n合成转写",nil);assert(md);
    NSString *text=[NSString stringWithContentsOfURL:md encoding:NSUTF8StringEncoding error:nil];assert([text containsString:@"# 合成 标题"]&&[text containsString:@"00:01"]);
    // The Markdown copy is named in the app's language (Chinese by default here), with the same content; a copy made
    // earlier keeps its name.
    NSString *language=TIOUILanguageOverride();assert([md.lastPathComponent isEqual:@"录音转写.md"]);
    TIOSetUILanguageOverride(@"en");NSURL *en=TIOMarkdownShareFile(home,@"合成\n标题",@"**说话人1 · 00:01**\n\n合成转写",nil);
    assert([en.lastPathComponent isEqual:@"Recording transcript.md"]&&[[NSString stringWithContentsOfURL:en encoding:NSUTF8StringEncoding error:nil] isEqual:text]);
    assert([fm fileExistsAtPath:md.path]&&[md.lastPathComponent isEqual:@"录音转写.md"]);TIOSetUILanguageOverride(language);
    assert(!TIOMarkdownShareFile(home,@"标题",@"",nil));
    NSURL *copy2=TIOAudioShareCopy(home,audio,nil);assert(copy2&&![copy isEqual:copy2]);
    // Shared: the copy's own folder goes, and no other. A file that is no copy of ours is left alone, also when it is asked for by name.
    TIORemoveShareCopy(home,copy2);assert(![fm fileExistsAtPath:copy2.URLByDeletingLastPathComponent.path]&&[fm fileExistsAtPath:copy.path]);
    NSURL *lifelog=[home URLByAppendingPathComponent:@"Documents/TurboIOAlwaysOnExports/0F0F0F0F-0F0F-4F0F-8F0F-0F0F0F0F0F0F/a.opus"],*base=copy.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent;
    NSURL *notes=[base URLByAppendingPathComponent:@"notes/n.md"],*away=[home URLByAppendingPathComponent:@"away"],*fake=[base URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    for(NSURL *u in @[lifelog,notes,[away URLByAppendingPathComponent:@"x"]])assert([fm createDirectoryAtURL:u.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]&&[content writeToURL:u atomically:NO]);
    assert([fm createSymbolicLinkAtURL:fake withDestinationURL:away error:nil]);
    for(NSURL *u in @[lifelog,notes,audio,[base URLByAppendingPathComponent:@"loose"],[fake URLByAppendingPathComponent:@"x"]]){TIORemoveShareCopy(home,u);}
    // Older than a day: gone. Younger, or not a copy's folder: kept.
    NSURL *(^folder)(NSURL *)=^(NSURL *u){return u.URLByDeletingLastPathComponent;};void(^age)(NSURL *,double)=^(NSURL *u,double hours){assert([fm setAttributes:@{NSFileModificationDate:[NSDate dateWithTimeIntervalSinceNow:-hours*3600]} ofItemAtPath:u.path error:nil]);};
    age(folder(copy),25);age(folder(md),23);age(folder(lifelog),1000);age(folder(notes),1000);age(away,1000);
    TIOClearOldShareCopies(home);
    assert(![fm fileExistsAtPath:folder(copy).path]);for(NSURL *u in @[md,en,lifelog,notes,audio,[away URLByAppendingPathComponent:@"x"]])assert([fm fileExistsAtPath:u.path]);
    // A copies' folder that is a link is not looked into.
    NSURL *moved=[home URLByAppendingPathComponent:@"moved"];assert([fm moveItemAtURL:base toURL:moved error:nil]&&[fm createSymbolicLinkAtURL:base withDestinationURL:moved error:nil]);
    age([moved URLByAppendingPathComponent:folder(md).lastPathComponent],1000);TIOClearOldShareCopies(home);TIORemoveShareCopy(home,md);assert([fm fileExistsAtPath:md.path]);
    assert([fm removeItemAtURL:home error:nil]);
    puts("PASS: audio allowlist, symlink rejection, independent copies, source preservation, UTF-8 Markdown named in the app's language, empty rejection, shared and day-old copies removed. Synthetic files only.");
}return 0;}
