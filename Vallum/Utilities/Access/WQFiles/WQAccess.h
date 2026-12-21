//
//  WQAccess.h
//  Vallum
//
//  Stands in for WQFiles' much larger WQAccess.h. It declares only what the
//  vendored WQHotdog.m and WQLaunchServices.m call. Vallum grants access to a
//  folder before reading it, so these are plain file system calls.
//

#import <Foundation/Foundation.h>
#import <sys/stat.h>

NS_ASSUME_NONNULL_BEGIN

/// Writes one line to Vallum's log
void wq_log(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

/// The names in a folder, or nil with a reason when it can't be listed
NSArray<NSString *> *_Nullable wq_list(NSString *dir, NSString *_Nullable *_Nullable errorText);

/// Calls each with every name in the folder until it returns NO. NO if the folder could not be listed.
BOOL wq_list_each(NSString *dir, BOOL (^each)(NSString *name));

/// The full paths of a folder's children. WQFiles can also scan by inode here,
/// which Vallum does not need, so maxInode, cancellation and progress are ignored.
NSArray<NSString *> *_Nullable wq_enumerate(NSString *dir, int64_t maxInode,
                                            id _Nullable cancellation,
                                            void (^_Nullable progress)(int64_t done, int64_t total, NSUInteger found));

/// A whole file, up to maxBytes (0 means no limit)
NSData *_Nullable wq_read(NSString *path, NSUInteger maxBytes, NSString *_Nullable *_Nullable errorText);

/// stat() that reports success as YES
BOOL wq_stat(NSString *path, struct stat *st);

/// Vallum runs worse_query through its own provider, so the vendored code never takes that route
BOOL wq_worse_query_available(void);

NS_ASSUME_NONNULL_END
