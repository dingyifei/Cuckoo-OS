// The name of the running firmware by its build code (FirmwareNames.m): the released builds and this release's own, any other code,
// and what is no code. In English and Chinese, and it never claims RayNeo's own firmware.
#import "FirmwareNames.h"
#import "FirmwarePins.h"
#import "TIOLanguage.h"
#include <assert.h>
static NSString *Fill(NSString *s,NSUInteger n){return [@"" stringByPaddingToLength:n withString:s startingAtIndex:0];}
int main(void){@autoreleasepool{
 NSString *const code=@"d05c7eca8d0ec9ad23acfc16f96dec332f8b96fd5d9f05793ca6ccf2cd04c638";   // TMG27's build code, typed by hand
 // The firmware that this release installs has its code in the table, also when it was built in this run.
 assert([[TIO_KNOWN_BUILDS allValues] containsObject:TIO_FW_DEFAULT_NAME]);
 // The table maps a code to a label and nothing here knows how a label looks.
 NSDictionary *planted=@{Fill(@"a1",64):@"TMG28",Fill(@"b2",64):@"1.0.7.22.1"};
 for(NSString *language in @[TIOLangEnglish,TIOLangChinese]){
  TIOSetUILanguageOverride(language);BOOL en=[language isEqual:TIOLangEnglish];
  NSString *unknown=en?@"Cuckoo OS, unknown build":@"咕咕OS，未知构建",*none=en?@"Not known":@"未知";
  for(NSString *c in @[code,code.uppercaseString])assert([TIOFirmwareShown(c) isEqual:en?@"Cuckoo OS TMG27":@"咕咕OS TMG27"]);
  assert([TIOFirmwareShownIn(planted,Fill(@"a1",64)) isEqual:en?@"Cuckoo OS TMG28":@"咕咕OS TMG28"]&&[TIOFirmwareShownIn(planted,Fill(@"b2",64)) isEqual:en?@"Cuckoo OS 1.0.7.22.1":@"咕咕OS 1.0.7.22.1"]);
  for(NSString *c in @[[@"e" stringByAppendingString:[code substringFromIndex:1]],[[code substringToIndex:63] stringByAppendingString:@"9"],Fill(@"4",64)])assert([TIOFirmwareShown(c) isEqual:unknown]);
  assert([TIOFirmwareShownIn(planted,code) isEqual:unknown]&&[TIOFirmwareShownIn(@{},code) isEqual:unknown]);
  assert([TIOFirmwareShown(nil) isEqual:none]);
  for(id c in @[@"",[code substringToIndex:63],[code stringByAppendingString:@"0"],[[code substringToIndex:63] stringByAppendingString:@"g"],[[code substringToIndex:63] stringByAppendingString:@" "],Fill(@"0",64),@27,NSNull.null,[code dataUsingEncoding:NSUTF8StringEncoding]])assert([TIOFirmwareShown(c) isEqual:none]);
  for(NSString *shown in @[TIOFirmwareShown(code),unknown,none])assert([shown rangeOfString:@"stock" options:NSCaseInsensitiveSearch].location==NSNotFound&&![shown containsString:@"原厂"]);
 }
 puts("PASS firmware names: released builds, this release's own, later label forms, unknown codes and no code, in English and Chinese");
}return 0;}
