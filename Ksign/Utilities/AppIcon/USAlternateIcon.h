//
//  USAlternateIcon.h
//  usign
//
//  Changes the app icon through LaunchServices directly. Unlike
//  UIApplication.setAlternateIconName, this shows no alert and works while
//  the app is in the background. Private API, so sideload builds only.
//  From iOS 26.1 lsd shows its alert for every change made here too, and the
//  completion only runs after the user taps OK.
//  Technique from Bryce Bostwick, "Tricking iOS Into Animating App Icons".
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// YES if this iOS version still has the private icon setter
BOOL USAlternateIconIsSupported(void);

/// Sets an alternate icon declared in CFBundleAlternateIcons, or the primary icon when name is nil.
void USSetAlternateIconSilently(NSString *_Nullable name, void (^_Nullable completion)(BOOL success, NSError *_Nullable error));

NS_ASSUME_NONNULL_END
