//
//  WQShim.m
//  Vallum
//
//  Plain implementations of the WQFiles calls the vendored code needs.
//  See WQAccess.h and WQLocalization.h.
//

#import "WQAccess.h"
#import "WQLocalization.h"
#import <dirent.h>
#import <stdio.h>

void wq_log(NSString *format, ...)
{
	va_list args;
	va_start(args, format);
	NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
	va_end(args);
	// stdout reaches Vallum's Logs page
	printf("[Installed Apps] %s\n", line.UTF8String);
	fflush(stdout);
}

NSArray<NSString *> *wq_list(NSString *dir, NSString **errorText)
{
	NSError *error = nil;
	NSArray<NSString *> *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:&error];
	if (!names && errorText) {
		*errorText = error.localizedDescription;
	}
	return names;
}

BOOL wq_list_each(NSString *dir, BOOL (^each)(NSString *name))
{
	DIR *folder = opendir(dir.fileSystemRepresentation);
	if (!folder) return NO;
	struct dirent *entry = NULL;
	while ((entry = readdir(folder)) != NULL) {
		if (strcmp(entry->d_name, ".") == 0 || strcmp(entry->d_name, "..") == 0) continue;
		NSString *name = [NSFileManager.defaultManager stringWithFileSystemRepresentation:entry->d_name length:strlen(entry->d_name)];
		if (!each(name)) break;
	}
	closedir(folder);
	return YES;
}

NSArray<NSString *> *wq_enumerate(NSString *dir, int64_t maxInode, id cancellation, void (^progress)(int64_t done, int64_t total, NSUInteger found))
{
	NSArray<NSString *> *names = wq_list(dir, NULL);
	if (!names) return nil;
	NSMutableArray<NSString *> *paths = [NSMutableArray arrayWithCapacity:names.count];
	for (NSString *name in names) {
		[paths addObject:[dir stringByAppendingPathComponent:name]];
	}
	return paths;
}

NSData *wq_read(NSString *path, NSUInteger maxBytes, NSString **errorText)
{
	NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
	if (!handle) {
		if (errorText) *errorText = @"could not open the file";
		return nil;
	}
	NSError *error = nil;
	NSData *data = maxBytes > 0
		? [handle readDataUpToLength:maxBytes error:&error]
		: [handle readDataToEndOfFileAndReturnError:&error];
	[handle closeAndReturnError:nil];
	if (!data && errorText) {
		*errorText = error.localizedDescription;
	}
	return data;
}

BOOL wq_stat(NSString *path, struct stat *st)
{
	return stat(path.fileSystemRepresentation, st) == 0;
}

BOOL wq_worse_query_available(void)
{
	return NO;
}

NSString *WQLocalized(NSString *key)
{
	return key;
}

NSString *WQLocalizedFormat(NSString *key, ...)
{
	va_list args;
	va_start(args, key);
	NSString *text = [[NSString alloc] initWithFormat:key arguments:args];
	va_end(args);
	return text;
}

NSString *WQVerbatim(NSString *text)
{
	return text;
}
