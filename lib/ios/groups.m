// lotus – App Groups for iOS apps that /ios mac turned into Mac apps.
//
// Many iOS apps keep their database or settings in an App Group folder, shared with their widgets. A Mac
// opens that folder only to apps whose Apple-issued profile names the group: signed on this Mac, the app gets the
// folder's path but cannot write there. The widgets stay on the iPhone anyway, so the group's folder moves into the
// app's own container: ~/Library/Containers/<app>/Data/Library/Lotus/Groups/<group>.
// (Settings of a group, UserDefaults(suiteName:), land in the app's container by themselves: the app keeps no
// group entitlement.)
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static NSURL *lotus_group_url(id self, SEL _cmd, NSString *group) {
  if (![group isKindOfClass:[NSString class]] || group.length == 0) return nil;
  NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/:"];
  NSString *name = [[group componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"_"];
  NSURL *lib = [[NSFileManager defaultManager] URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
  if (!lib) return nil;
  NSURL *url = [[lib URLByAppendingPathComponent:@"Lotus/Groups" isDirectory:YES] URLByAppendingPathComponent:name isDirectory:YES];
  [[NSFileManager defaultManager] createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:NULL];
  return url;
}

__attribute__((constructor)) static void lotus_groups_init(void) {
  Method m = class_getInstanceMethod([NSFileManager class], @selector(containerURLForSecurityApplicationGroupIdentifier:));
  if (m) method_setImplementation(m, (IMP)lotus_group_url);
}
