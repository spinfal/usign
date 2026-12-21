//
//  WQCore.h
//  Vallum
//
//  The lock macro WQLaunchServices.m uses, copied unchanged from WQCore.h in
//  https://github.com/kolbicz/WQFiles at commit 61e64d3fe107c209f5f87b3975b6fa0e140a5427 (GPL-3.0-or-later).
//

#import <Foundation/Foundation.h>

#define WQ_DEFINE_LOCK(name) \
    static id name(void) { \
        static id lock; \
        static dispatch_once_t once; \
        dispatch_once(&once, ^{ lock = [NSObject new]; }); \
        return lock; \
    }
