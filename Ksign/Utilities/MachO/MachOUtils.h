//
//  MachOUtils.h
//  Feather
//
//  Created by samara on 12.06.2025.
//

@import Darwin;
@import Foundation;
@import MachO;

#define KS_SDK_VERSION_26_0 0x001A0000
#define KS_SDK_VERSION_27_1 0x001B0100

NSString *LCPatchMachOFixupARM64eSlice(const char *path);
/// Sets the SDK version (xxxx.yy.zz nibbles) in LC_BUILD_VERSION, or in LC_VERSION_MIN_IPHONEOS
/// when a slice has no LC_BUILD_VERSION, on every 64-bit slice. Returns a per-slice log.
NSString *LCPatchMachOSDKVersion(const char *path, uint32_t sdkVersion);
