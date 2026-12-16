// The stock app's side of a call in FeaturesOffOriginTests.m: a reply block whose code lives in a library of its own beside the test
// program, as Flutter.framework's does in the app bundle. Built as a dylib by test.py; no test of its own.
#import <Foundation/Foundation.h>
void (^StockReply(void (^sink)(id)))(id);
void (^StockReply(void (^sink)(id)))(id){return [^(id value){sink(value);} copy];}
