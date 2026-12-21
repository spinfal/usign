//
//  WQAccessSafety.h
//  Vallum
//
//  The two helpers WQHotdog.m uses, copied unchanged from WQAccessSafety.h in
//  https://github.com/kolbicz/WQFiles at commit 61e64d3fe107c209f5f87b3975b6fa0e140a5427 (GPL-3.0-or-later).
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The bundle ID the Siri Shortcuts service (siriactionsd) identifies a
// client by: -[VCAccessSpecifier bundleIdentifierFromTask] (iOS 17.3.1 and
// 27.2) takes the part after the team ID of the application-identifier
// entitlement ("TEAMID.bundle.id"), or the code-signing identifier when
// there is none. allowConnection then refuses any client without an
// LSBundleRecord under that ID (XPC interrupted, then 4097). nil when
// neither is there.
static inline NSString *WQSiriClientBundleID(NSString *applicationIdentifier, NSString *signingIdentifier)
{
    if (applicationIdentifier.length) {
        NSRange dot = [applicationIdentifier rangeOfString:@"."];
        if (dot.location == NSNotFound) return applicationIdentifier;
        NSString *bundle = [applicationIdentifier substringFromIndex:NSMaxRange(dot)];
        return bundle.length ? bundle : nil;
    }
    return signingIdentifier.length ? signingIdentifier : nil;
}

// Signulous signs every app under an App ID of its own, "app.<word><digits>.
// <word><digits>" (seen: app.black2545.jasper7513, issue #95), and keeps the
// app's own bundle ID unless "Match provisioning identifier" is on. Loose on
// purpose: only used to name that option in a message.
static inline BOOL WQSiriIDLooksLikeSignulous(NSString *bundleID)
{
    if (!bundleID.length) return NO;
    NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:@"^app\\.[a-z]+[0-9]+\\.[a-z]+[0-9]+$" options:0 error:nil];
    return [pattern firstMatchInString:bundleID options:0 range:NSMakeRange(0, bundleID.length)] != nil;
}

NS_ASSUME_NONNULL_END
