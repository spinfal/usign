//
//  VLAppIcon.h
//  Vallum
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Another app's icon from iOS, or nil when iOS only has its blank placeholder.
/// Call on the main thread: UIKit's icon call waits for it.
@interface VLAppIcon : NSObject
+ (nullable UIImage *)iconForBundleID:(NSString *)bundleID;
@end

NS_ASSUME_NONNULL_END
