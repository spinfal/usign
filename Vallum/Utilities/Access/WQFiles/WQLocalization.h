//
//  WQLocalization.h
//  Vallum
//
//  Stands in for WQFiles' WQLocalization.h. The vendored files' keys are plain
//  English, and Vallum shows its own wording for their errors, so these return
//  the text as it is.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

NSString *WQLocalized(NSString *key);
NSString *WQLocalizedFormat(NSString *key, ...) NS_FORMAT_FUNCTION(1, 2);
NSString *_Nullable WQVerbatim(NSString *_Nullable text);

NS_ASSUME_NONNULL_END
