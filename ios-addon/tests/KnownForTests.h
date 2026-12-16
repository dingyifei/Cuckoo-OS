// The memory of known glasses (GlassesKnown.m, the real one) for tests that link ProtocolContext.m: the app's one memory is here a
// suite of this test program's own, empty at the start and removed at the end, so no test reads or changes the app's.
#import "GlassesKnown.h"
#import <objc/runtime.h>
#include <stdlib.h>
#include <unistd.h>
static NSString *KnownSuite;
static void KnownRemove(void){@autoreleasepool{[[NSUserDefaults new] removePersistentDomainForName:KnownSuite];}}
__attribute__((constructor)) static void KnownOwnSuite(void){@autoreleasepool{
 KnownSuite=[NSString stringWithFormat:@"org.turboio.tests.known.%d",getpid()];KnownRemove();atexit(KnownRemove);
 TIOGlassesKnown *memory=[[TIOGlassesKnown alloc]initWithDefaults:[[NSUserDefaults alloc]initWithSuiteName:KnownSuite]];
 method_setImplementation(class_getClassMethod(TIOGlassesKnown.class,@selector(shared)),imp_implementationWithBlock(^TIOGlassesKnown *(__unused id self){return memory;}));
}}
