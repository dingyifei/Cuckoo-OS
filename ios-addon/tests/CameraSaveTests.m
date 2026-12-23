// The camera page after a photo that Photos refused to store: the page's own code runs with a stand-in photo and photo library. The glasses
// take a press and a turn only while the phone is live, so the error must end by itself, as after a photo that could not be taken.
#import "FeaturesOffHarness.h"
#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import "camera-v1/CameraUI.h"
#import "camera-v1/CameraLink.h"
#import "camera-v1/camera.h"
#import "ExperimentalOTAFlash.h"
#import "ResearchUI.h"
#import "TIOConfirm.h"
#import "TIOLanguage.h"

NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
BOOL TDPPhoneAutomaticIdle(void){return YES;}
UIColor *TIOAccent(void){return UIColor.systemBlueColor;}
void TIONotice(UIViewController *from,NSString *title,NSString *message){(void)from;(void)title;(void)message;}
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,dispatch_block_t confirmed){(void)from;(void)title;(void)message;(void)action;(void)destructive;(void)confirmed;}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}

@interface Photo:NSObject
@end
@implementation Photo
- (NSData *)fileDataRepresentation{return [@"not a picture" dataUsingEncoding:NSUTF8StringEncoding];}
@end
static BOOL Stores;
@interface Library:NSObject
@end
@implementation Library
- (void)performChanges:(dispatch_block_t)changes completionHandler:(void(^)(BOOL,NSError *))done{(void)changes;done(Stores,Stores?nil:[NSError errorWithDomain:@"test" code:1 userInfo:nil]);}
@end
static unsigned Phase(id page){return [[page valueForKey:@"phase"] unsignedIntValue];}
static void Taken(id page){
 [page setValue:@YES forKey:@"capturing"];[page setValue:@(TC_CAPTURING) forKey:@"phase"];[page setValue:nil forKey:@"failure"];
 [page captureOutput:(id)[NSObject new] didFinishProcessingPhoto:(id)[Photo new] error:nil];
 for(int i=0;i<40&&[[page valueForKey:@"capturing"] boolValue];i++)Spin(0.02);
 CHECK(![[page valueForKey:@"capturing"] boolValue]);
}
int main(void){@autoreleasepool{
 Library *library=[Library new];method_setImplementation(class_getClassMethod(PHPhotoLibrary.class,@selector(sharedPhotoLibrary)),imp_implementationWithBlock(^(id cls){(void)cls;return library;}));
 Features=YES;UIViewController *page=TCCameraController();[page loadViewIfNeeded];[page setValue:@YES forKey:@"wants"];
 NSString *refused=TIOText(@"保存照片失败，请检查照片权限和存储空间。");
 // Not stored: the glasses are told, and the camera is live again after a second. The page goes on saying why.
 Taken(page);CHECK(Phase(page)==TC_ERROR&&[[page valueForKey:@"failure"] isEqual:refused]);
 Spin(1.2);CHECK(Phase(page)==TC_LIVE&&[[page valueForKey:@"failure"] isEqual:refused]);
 // A press on the phone within that second keeps its own phase.
 Taken(page);[page setValue:@(TC_COUNTDOWN) forKey:@"phase"];Spin(1.2);CHECK(Phase(page)==TC_COUNTDOWN);
 // Stored: Saved, which the page's tick ends, not this.
 Stores=YES;Taken(page);CHECK(Phase(page)==TC_SAVED);Spin(1.2);CHECK(Phase(page)==TC_SAVED);
 // Stopped meanwhile: nothing changes any more.
 Stores=NO;Taken(page);[page setValue:@NO forKey:@"wants"];Spin(1.2);CHECK(Phase(page)==TC_ERROR);
 printf("PASS: camera, a photo that could not be stored (%u checks)\n",Checks);
}return 0;}
