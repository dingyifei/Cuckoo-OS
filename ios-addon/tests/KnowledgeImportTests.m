#import <Foundation/Foundation.h>
#import "KnowledgeClient.h"
#include <assert.h>
#include <stdio.h>
/* Host test of the knowledge connection import (KnowledgeClient.m TIOImportKnowledgeConnection). The Knowledge page says
 * the token is kept only in this phone's Keychain, so a file the import has read is deleted whether its connection is
 * accepted or refused: before, a refused file stayed in Documents with the token in it. A file the import does not read
 * (over 8 KB, or not a regular file) is left alone. Only refused connections are imported here, so nothing is written to
 * the Keychain or to the knowledge settings. Built with -DNSHomeDirectory=TIOTestHome: Documents is a temporary folder. */
static NSString *Root;
NSString *NSHomeDirectory(void){assert(Root.length);return Root;}   // test.py defines NSHomeDirectory=TIOTestHome for every linked source
static NSString *ImportPath(void){return [Root stringByAppendingPathComponent:@"Documents/TurboIOKnowledgeConnection.json"];}
static NSData *JSON(id object){NSData *data=[NSJSONSerialization dataWithJSONObject:object options:0 error:nil];assert(data);return data;}
// Writes the import file, runs the import and says whether the file is still there.
static BOOL Left(NSData *data){
 assert([data writeToFile:ImportPath() atomically:YES]);
 TIOImportKnowledgeConnection();
 BOOL left=[NSFileManager.defaultManager fileExistsAtPath:ImportPath()];
 [NSFileManager.defaultManager removeItemAtPath:ImportPath() error:nil];
 return left;
}

int main(void){@autoreleasepool{
 Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"knowledge-import-" stringByAppendingString:NSUUID.UUID.UUIDString]];
 assert([NSFileManager.defaultManager createDirectoryAtPath:[Root stringByAppendingPathComponent:@"Documents"] withIntermediateDirectories:YES attributes:nil error:nil]);
 NSString *token=[@"" stringByPaddingToLength:40 withString:@"a" startingAtIndex:0],*endpoint=TIOKnowledgeEndpoint();
 // Refused, each before any Keychain write (TIOConfigureKnowledge checks the address first, then the token's form):
 // the file was read, so it is gone.
 assert(!Left(JSON(@{@"endpoint":@"http://example.com/api/turbo-knowledge",@"token":token})));       // not https
 assert(!Left(JSON(@{@"endpoint":@"https://example.com/other",@"token":token})));                    // another path
 assert(!Left(JSON(@{@"endpoint":@"https://example.com/api/turbo-knowledge?x=1",@"token":token})));  // a query
 assert(!Left(JSON(@{@"endpoint":@"https://example.com/api/turbo-knowledge",@"token":@"short"})));   // a token too short
 assert(!Left(JSON(@{@"endpoint":@"https://example.com/api/turbo-knowledge"})));                     // no token
 assert(!Left(JSON(@[@"not",@"an",@"object"])));
 assert(!Left([@"{not json" dataUsingEncoding:NSUTF8StringEncoding]));
 // Nothing refused was stored.
 assert([TIOKnowledgeEndpoint() isEqual:endpoint]);
 // Not read, so not deleted: a file over 8 KB, and a folder of that name.
 NSMutableData *large=[JSON(@{@"endpoint":@"http://example.com/api/turbo-knowledge",@"token":token}) mutableCopy];[large increaseLengthBy:8193];
 assert(Left(large));
 assert([NSFileManager.defaultManager createDirectoryAtPath:ImportPath() withIntermediateDirectories:NO attributes:nil error:nil]);
 TIOImportKnowledgeConnection();BOOL folder=NO;
 assert([NSFileManager.defaultManager fileExistsAtPath:ImportPath() isDirectory:&folder]&&folder);
 [NSFileManager.defaultManager removeItemAtPath:Root error:nil];
 puts("PASS knowledge import: a file that was read is deleted when its connection is refused, a file not read stays");
}return 0;}
