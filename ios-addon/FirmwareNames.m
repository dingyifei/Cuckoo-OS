#import "FirmwareNames.h"
#import "FirmwarePins.h"
#import "TIOLanguage.h"
static BOOL IsBuildCode(NSString *code){
    if(![code isKindOfClass:NSString.class]||code.length!=64)return NO;
    if([code rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"].invertedSet].location!=NSNotFound)return NO;
    return [code stringByReplacingOccurrencesOfString:@"0" withString:@""].length>0;
}
NSString *TIOFirmwareShownIn(NSDictionary<NSString *,NSString *> *builds,NSString *build){
    if(!IsBuildCode(build))return TIOText(@"firmware.notKnown");
    NSString *label=builds[build.lowercaseString];
    return label?[NSString stringWithFormat:TIOText(/*i18n:id*/@"firmware.known"),label]:TIOText(@"firmware.unknownBuild");
}
NSString *TIOFirmwareShown(NSString *build){return TIOFirmwareShownIn(TIO_KNOWN_BUILDS,build);}
