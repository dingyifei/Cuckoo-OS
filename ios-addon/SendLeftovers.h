#import <Foundation/Foundation.h>
// For the transports that put each file into a folder of its own, <root>/<UUID>/, until RayNeo has sent it. RayNeo forgets its files when the
// app ends, so what an earlier run left behind is sent by nobody any more, and a transport refuses every send at 512 folders. This clears
// them, once per root and app launch, before the transport's first folder is made. It goes only for folders with a UUID as their name; a link
// with such a name stays, and one inside such a folder is removed without being followed. The caller has checked that the root is a folder and
// no link. Main thread.
static void TIOClearSendLeftovers(NSURL *root){
 static NSMutableSet<NSString *> *cleared;if(!cleared)cleared=[NSMutableSet new];
 NSString *path=root.path;if(!path.length||[cleared containsObject:path])return;[cleared addObject:path];
 NSFileManager *fm=NSFileManager.defaultManager;
 for(NSString *name in [fm contentsOfDirectoryAtPath:path error:nil]){
  if(![[NSUUID alloc]initWithUUIDString:name])continue;NSString *item=[path stringByAppendingPathComponent:name];
  if([[fm attributesOfItemAtPath:item error:nil][NSFileType] isEqual:NSFileTypeDirectory])[fm removeItemAtPath:item error:nil];
 }
}
