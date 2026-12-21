//
//  VLAppIcon.m
//  Vallum
//
//  The functions between the markers below are copied unchanged from WQUI.m in
//  https://github.com/kolbicz/WQFiles at commit 61e64d3fe107c209f5f87b3975b6fa0e140a5427 (GPL-3.0-or-later).
//

#import "VLAppIcon.h"
#import "WQAccess.h"
#import "WQCore.h"
#import <objc/message.h>

WQ_DEFINE_LOCK(wq_icon_notes_lock)

// Copied from WQFiles, start
// Private: app icon by bundle id (in UIKit; guarded with respondsToSelector).
@interface UIImage (WQPrivate)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)bid format:(int)fmt scale:(CGFloat)scale;
@end

// Small grey fingerprint of an icon, to recognise iOS's blank placeholder.
static NSData *wq_icon_fingerprint(UIImage *img)
{
    const size_t s = 12;
    uint8_t px[12 * 12 * 4] = {0};
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(px, s, s, 8, s * 4, cs, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!ctx) return nil;
    if (img.CGImage) CGContextDrawImage(ctx, CGRectMake(0, 0, s, s), img.CGImage);
    CGContextRelease(ctx);
    return [NSData dataWithBytes:px length:sizeof(px)];
}

static UIImage *wq_raw_icon(NSString *bundleID)
{
    if (![UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) return nil;
    CGFloat scale = 2.0; // Safe fallback for background preparation without UI context.
    if (NSThread.isMainThread) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if ([scene isKindOfClass:UIWindowScene.class] && scene.activationState == UISceneActivationStateForegroundActive) {
                scale = ((UIWindowScene *)scene).screen.scale;
                break;
            }
        }
    }
    return [UIImage _applicationIconImageForBundleIdentifier:bundleID format:2 scale:scale];
}

// YES when two fingerprints are near-identical (small rendering differences).
static BOOL wq_icon_fingerprints_match(NSData *a, NSData *b)
{
    if (!a || !b || a.length != b.length) return NO;
    const uint8_t *x = a.bytes, *y = b.bytes;
    unsigned long diff = 0;
    for (NSUInteger i = 0; i < a.length; i++) diff += (unsigned long)abs((int)x[i] - (int)y[i]);
    return diff / a.length < 8;
}

// iOS's placeholder is a flat grey square with a faint grid: no colour and
// almost no contrast. Real icons, even grey ones like Settings, have strong
// contrast (measured: placeholder sd 8–9, Settings 33–42).
static BOOL wq_icon_fingerprint_looks_blank(NSData *fp)
{
    const uint8_t *p = fp.bytes;
    double sum = 0, squares = 0;
    NSUInteger n = 0;
    for (NSUInteger i = 0; i + 3 < fp.length; i += 4) {
        if (p[i + 3] < 200) continue;   // rounded corners
        int r = p[i], g = p[i + 1], b = p[i + 2];
        if (MAX(r, MAX(g, b)) - MIN(r, MIN(g, b)) > 6) return NO;   // coloured
        double l = 0.299 * r + 0.587 * g + 0.114 * b;
        sum += l;
        squares += l * l;
        n++;
    }
    if (n < 40) return NO;
    double mean = sum / (double)n;
    return sqrt(MAX(0.0, squares / (double)n - mean * mean)) < 16;
}

// The real icon for bundleID, or nil when iOS only has its placeholder.
// iOS draws the placeholder light or dark depending on the appearance at the
// time, so every variant seen is remembered: a blank-looking icon that matches
// none is compared with the placeholder iOS draws right now.
static UIImage *wq_real_icon(NSString *bundleID)
{
    // Not dispatch_once: off the main thread UIKit's icon call waits for the
    // main thread, so a background icon warm-up inside a once-block while a
    // table cell on the main thread waited for the same block deadlocked
    // (frozen UI, then a watchdog kill). UIKit is only called outside the
    // lock; the lock only guards the list.
    static NSMutableArray<NSData *> *placeholders;
    static NSObject *guard;
    static dispatch_once_t guardOnce;   // only allocates, never calls UIKit
    dispatch_once(&guardOnce, ^{ guard = [NSObject new]; placeholders = [NSMutableArray new]; });
    UIImage *raw = wq_raw_icon(bundleID);
    if (!raw || !raw.CGImage) return nil;
    NSData *fp = wq_icon_fingerprint(raw);
    if (!fp) return raw;
    NSArray<NSData *> *known;
    @synchronized (guard) { known = [placeholders copy]; }
    for (NSData *placeholder in known) if (wq_icon_fingerprints_match(fp, placeholder)) return nil;
    if (known.count && !wq_icon_fingerprint_looks_blank(fp)) return raw;
    NSData *current = wq_icon_fingerprint(wq_raw_icon(@"cz.kolbi.wqfiles.no-such-app"));
    if (!current) return raw;
    @synchronized (guard) {
        BOOL seen = NO;
        for (NSData *placeholder in placeholders) if (wq_icon_fingerprints_match(current, placeholder)) { seen = YES; break; }
        if (!seen && placeholders.count < 8) [placeholders addObject:current];
    }
    return wq_icon_fingerprints_match(fp, current) ? nil : raw;
}

// LaunchServices stores a copy of every icon for SpringBoard. On releases
// where UIKit only hands out the placeholder, -[LSApplicationProxy
// iconDataForVariant:] can still return the rendered icon data. It is private
// and absent/refused on some releases, so every call is optional and guarded;
// nil simply falls through to the bundle/App Store paths.
static UIImage *wq_ls_proxy_icon(NSString *bundleID)
{
    static NSUInteger notes;
    Class cls = NSClassFromString(@"LSApplicationProxy");
    SEL factory = NSSelectorFromString(@"applicationProxyForIdentifier:");
    if (!cls || ![cls respondsToSelector:factory]) return nil;
    id proxy = ((id (*)(id, SEL, id))objc_msgSend)(cls, factory, bundleID);
    if (!proxy) return nil;
    SEL plain = NSSelectorFromString(@"iconDataForVariant:");
    SEL withOptions = NSSelectorFromString(@"iconDataForVariant:withOptions:");
    for (NSNumber *variant in @[@2, @1, @0]) {
        id data = nil;
        @try {
            if ([proxy respondsToSelector:plain])
                data = ((id (*)(id, SEL, int))objc_msgSend)(proxy, plain, variant.intValue);
            else if ([proxy respondsToSelector:withOptions])
                data = ((id (*)(id, SEL, int, id))objc_msgSend)(proxy, withOptions, variant.intValue, nil);
        } @catch (NSException *__unused ex) {
            return nil;
        }
        if (![data isKindOfClass:NSData.class] || [data length] < 64) continue;
        UIImage *image = [UIImage imageWithData:data];
        if (!image.CGImage) continue;
        @synchronized (wq_icon_notes_lock()) {
            if (notes < 4) {
                notes++;
                wq_log(@"icon: %@: LaunchServices iconData v%@ (%lu bytes)", bundleID, variant, (unsigned long)[data length]);
            }
        }
        return image;
    }
    return nil;
}
// Copied from WQFiles, end

@implementation VLAppIcon

+ (UIImage *)iconForBundleID:(NSString *)bundleID
{
	if (!bundleID.length) return nil;
	UIImage *icon = wq_real_icon(bundleID);
	return icon ?: wq_ls_proxy_icon(bundleID);
}

@end
