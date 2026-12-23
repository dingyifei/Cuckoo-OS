// The words of the Dashboard page. Here: the licenses of the pixel fonts (BoardFontLicenses.h). The app carries every file of
// firmware/src/font-v1/LICENSES byte for byte, and the page that shows them has every word, in order, each file under its font's name.
// Argument: that folder.
#undef NDEBUG
#import <Foundation/Foundation.h>
#include "BoardFontLicenses.h"
#include <assert.h>

static NSArray<NSString *> *Words(NSString *text) {
    return [[text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
}

static void Licenses(NSString *folder) {
    NSDictionary<NSString *, NSString *> *fileOf = @{@"Fusion Pixel Font":@"fusion-pixel-OFL.txt", @"Ark Pixel Font":@"ark-pixel-OFL.txt", @"Galmuri":@"galmuri-LICENSE.txt",
                                                     @"Cubic 11":@"cubic-11-OFL.txt", @"GNU Unifont":@"unifont-OFL.txt"};
    size_t count = 0;
    const TIOBoardFontLicense *licenses = tio_board_font_licenses(&count);
    NSArray *files = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"NOT SELF BEGINSWITH '.'"]];
    assert(files.count && [[NSSet setWithArray:files] isEqual:[NSSet setWithArray:fileOf.allValues]] && count == files.count);   // a file added there belongs in the app too
    NSString *page = [NSString stringWithUTF8String:tio_board_font_licenses_page()];
    assert(page.length && ![page containsString:@"\r"] && tio_board_font_licenses_page() == tio_board_font_licenses_page());
    NSArray<NSString *> *shown = Words(page);
    NSUInteger at = 0, from = 0;
    NSMutableSet *names = [NSMutableSet new];
    for (size_t i = 0; i < count; i++) {
        NSString *name = @(licenses[i].name);
        [names addObject:name];
        NSData *file = [NSData dataWithContentsOfFile:[folder stringByAppendingPathComponent:fileOf[name]]];
        assert(file.length && [file isEqualToData:[NSData dataWithBytes:licenses[i].text length:licenses[i].length]]);
        NSString *text = [[NSString alloc] initWithData:file encoding:NSUTF8StringEncoding];
        // Every word of the file, in one piece, after what came before.
        NSArray<NSString *> *words = Words(text);
        if (![text hasPrefix:[name stringByAppendingString:@"\n"]]) at += Words(name).count;
        assert(at + words.count <= shown.count && [[shown subarrayWithRange:NSMakeRange(at, words.count)] isEqual:words]);
        at += words.count;
        // The name is the first line of a paragraph of more than one line: a heading (TIOHelpView).
        NSRange heading = [page rangeOfString:[name stringByAppendingString:@"\n"] options:0 range:NSMakeRange(from, page.length - from)];
        assert(heading.location != NSNotFound && (heading.location == 0 || [[page substringWithRange:NSMakeRange(heading.location - 2, 2)] isEqual:@"\n\n"]));
        assert([page characterAtIndex:NSMaxRange(heading)] != '\n');
        from = NSMaxRange(heading);
    }
    assert(at == shown.count && names.count == count);   // nothing else on the page
}

int main(int argc, char **argv) {
    @autoreleasepool {
        assert(argc == 2);
        Licenses(@(argv[1]));
        puts("BoardWordsTests: PASS");
    }
    return 0;
}
