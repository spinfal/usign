//
//  USAlternateIcon.m
//  usign
//

#import "USAlternateIcon.h"
#import <objc/message.h>

// LSApplicationProxy's setter. The block really takes a BOOL first, then the error.
typedef void (^USIconResult)(BOOL success, NSError *_Nullable error);

static id _Nullable USCurrentBundleProxy(void) {
	Class proxyClass = NSClassFromString(@"LSBundleProxy");
	SEL current = NSSelectorFromString(@"bundleProxyForCurrentProcess");
	if (!proxyClass || ![proxyClass respondsToSelector:current]) {
		return nil;
	}
	return ((id (*)(id, SEL))objc_msgSend)(proxyClass, current);
}

static SEL USSetterSelector(void) {
	return NSSelectorFromString(@"setAlternateIconName:withResult:");
}

BOOL USAlternateIconIsSupported(void) {
	id proxy = USCurrentBundleProxy();
	return proxy != nil && [proxy respondsToSelector:USSetterSelector()];
}

void USSetAlternateIconSilently(NSString *_Nullable name, void (^_Nullable completion)(BOOL, NSError *_Nullable)) {
	id proxy = USCurrentBundleProxy();
	SEL setter = USSetterSelector();
	if (!proxy || ![proxy respondsToSelector:setter]) {
		if (completion) {
			completion(NO, [NSError errorWithDomain:@"USAlternateIcon" code:1 userInfo:@{
				NSLocalizedDescriptionKey: @"This iOS version does not allow silent icon changes."
			}]);
		}
		return;
	}
	USIconResult result = ^(BOOL success, NSError *_Nullable error) {
		if (completion) {
			completion(success, error);
		}
	};
	((void (*)(id, SEL, NSString *_Nullable, USIconResult))objc_msgSend)(proxy, setter, name, result);
}
