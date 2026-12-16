// The note about RayNeo's download folder in the real wire log (kind ota.folder): the log is what each step of a flash is judged by, so
// the recorder's own redaction must leave every field as it was, and no name of a person, device or account may get that far. The note is
// made as the firmware page makes it (LookAtFolder in ExperimentalOTAUI.m; package.test.mjs has that call).
#import "ExperimentalOTA.h"
#import "OTAWizardModel.h"
#import "WireLog.h"
#include <assert.h>
static NSDictionary *Prefs(NSString *value){return value?@{@"flutter.user_4711_ota_firmware_auto_update":value}:@{};}
int main(void){@autoreleasepool{
    NSFileManager *fm=NSFileManager.defaultManager;NSURL *root=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES].URLByResolvingSymlinksInPath;
    NSURL *ota=[root URLByAppendingPathComponent:@"ota" isDirectory:YES],*own=[ota URLByAppendingPathComponent:TIOOTAReleaseFolder() isDirectory:YES],*log=[root URLByAppendingPathComponent:@"log" isDirectory:YES];
    assert([fm createDirectoryAtURL:own withIntermediateDirectories:YES attributes:nil error:nil]);NSData *five=[@"12345" dataUsingEncoding:NSUTF8StringEncoding];
    for(NSString *name in @[@"fota_1765432100000.bin",@"AB12CD34-9f3e77.txt",@"someone@example.com.zip",@"left over.zip"])assert([five writeToURL:[ota URLByAppendingPathComponent:name] atomically:NO]);
    assert([five writeToURL:[own URLByAppendingPathComponent:@"nuttx_ap.bin"] atomically:NO]);
    NSMutableArray<NSDictionary *> *notes=[NSMutableArray new];
    for(NSNumber *after in @[@NO,@YES])for(NSString *value in @[@"false",@"true",@""])[notes addObject:TIOOTAFolderNote(TIOOTAFolderFacts(ota,after.boolValue),Prefs(value.length?value:nil))];
    assert([notes[0][@"entries"] count]==6&&[notes[0][@"unexpected"] intValue]>0&&[notes[0][@"autoUpdate"] isEqual:@"off"]&&[notes[1][@"autoUpdate"] isEqual:@"on"]&&[notes[2][@"autoUpdate"] isEqual:@"not set"]);
    TIOWireLogConfigure(log,0,0);TIOWireLogNativeNote(@"ota.folder",notes[0]);   // not recording: nothing is kept
    assert(TIOWireLogStart());for(NSDictionary *note in notes)TIOWireLogNativeNote(@"ota.folder",note);TIOWireLogStop();TIOWireLogDrainForTest();
    NSMutableString *all=[NSMutableString new];for(NSURL *u in TIOWireLogFiles())[all appendString:[NSString stringWithContentsOfURL:u encoding:NSUTF8StringEncoding error:nil]?:@""];
    NSMutableArray<NSDictionary *> *written=[NSMutableArray new];
    for(NSString *line in [all componentsSeparatedByString:@"\n"]){id r=line.length?[NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]:nil;if([r isKindOfClass:NSDictionary.class]&&[r[@"kind"] isEqual:@"ota.folder"])[written addObject:r];}
    assert(written.count==notes.count);
    for(NSUInteger i=0;i<notes.count;i++){assert([written[i][@"dir"] isEqual:@"native.note"]&&[written[i][@"fields"] isEqual:notes[i]]);   // field by field, nothing changed or left out
        NSString *fields=[written[i][@"fields"] description];for(NSString *no in @[@"4711",@"1765432100000",@"AB12",@"9f3e",@"someone",ota.path])assert(![fields containsString:no]);}
    assert([all containsString:@"left over.zip"]&&[all containsString:@"nuttx_ap.bin"]);
    assert([fm removeItemAtURL:root error:nil]);puts("PASS folder note: what the page saw in RayNeo's download folder stands in the wire log unchanged, with no name of an account or device");
}return 0;}
