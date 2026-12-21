#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

#include "PixelCapBridge.h"

static void describe(char *error, size_t size, NSString *message) {
    if (error && size) strlcpy(error, message.UTF8String ?: "unknown error", size);
}

// Signatures seen on macOS 27.2.1. A mismatch means Apple changed something,
// and calling through the old signature would be unsafe.
static NSDictionary<NSString *, NSString *> *expectedMethods(void) {
    return @{
        @"initWithClientName:": @"@24@0:8@16",
        @"isMCLSupported": @"B16@0:8",
        @"getMCLLimitWithError:": @"C24@0:8^@16",
        @"isMCLCurrentlyEnabled:": @"Q24@0:8^@16",
        @"setMCLLimit:error:": @"B28@0:8C16^@20",
        @"disableMCL:": @"B24@0:8^@16",
        @"isSmartChargingCurrentlyEnabled:": @"Q24@0:8^@16",
        @"enableSmartCharging:": @"B24@0:8^@16",
        @"disableSmartCharging:": @"B24@0:8^@16",
    };
}

static NSString *gProblem;
static bool gEnableMCLAvailable = false;

static id client(void) {
    static id instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (!dlopen("/System/Library/PrivateFrameworks/PowerUI.framework/PowerUI", RTLD_NOW)) {
            gProblem = @"PowerUI framework not found";
            return;
        }
        Class cls = NSClassFromString(@"PowerUISmartChargeClient");
        if (!cls) {
            gProblem = @"PowerUISmartChargeClient not found";
            return;
        }
        NSDictionary *expected = expectedMethods();
        for (NSString *name in expected) {
            Method method = class_getInstanceMethod(cls, NSSelectorFromString(name));
            const char *types = method ? method_getTypeEncoding(method) : NULL;
            if (!types || ![expected[name] isEqualToString:@(types)]) {
                gProblem = [NSString stringWithFormat:@"%@ is missing or has changed", name];
                return;
            }
        }
        @try {
            // Transfer alloc's +1 ownership to initWithClientName: and take back its +1 return so ARC won't double-free on nil.
            id made = (__bridge_transfer id)((void *(*)(void *, SEL, id))objc_msgSend)((__bridge_retained void *)[cls alloc], sel_registerName("initWithClientName:"), @"PixelCap");
            if (!made || !((BOOL(*)(id, SEL))objc_msgSend)(made, sel_registerName("isMCLSupported"))) {
                gProblem = @"this Mac doesn't support a charge limit";
                return;
            }
            instance = made;
            Method enableMethod = class_getInstanceMethod(cls, NSSelectorFromString(@"enableMCL:"));
            const char *enableTypes = enableMethod ? method_getTypeEncoding(enableMethod) : NULL;
            gEnableMCLAvailable = enableTypes != NULL && strcmp(enableTypes, "B24@0:8^@16") == 0;
        } @catch (NSException *exception) {
            gProblem = exception.reason;
        }
    });
    return instance;
}

static bool finish(BOOL ok, NSError *failure, NSString *what, char *error, size_t size) {
    if (ok && !failure) return true;
    describe(error, size, [NSString stringWithFormat:@"%@: %@", what, failure.localizedDescription ?: @"refused"]);
    return false;
}

static bool perform(SEL selector, char *error, size_t size) {
    @autoreleasepool {
        id c = client();
        if (!c) { describe(error, size, gProblem); return false; }
        @try {
            NSError *failure = nil;
            BOOL ok = ((BOOL(*)(id, SEL, NSError **))objc_msgSend)(c, selector, &failure);
            return finish(ok, failure, NSStringFromSelector(selector), error, size);
        } @catch (NSException *exception) {
            describe(error, size, exception.reason);
            return false;
        }
    }
}

bool pixelcap_limit_available(char *error, size_t size) {
    @autoreleasepool {
        if (client()) return true;
        describe(error, size, gProblem);
        return false;
    }
}

bool pixelcap_limit_read(int *limit, bool *limit_on, bool *optimized_on, char *error, size_t size) {
    @autoreleasepool {
        id c = client();
        if (!c) { describe(error, size, gProblem); return false; }
        @try {
            NSError *failure = nil;
            unsigned char value = ((unsigned char(*)(id, SEL, NSError **))objc_msgSend)(c, sel_registerName("getMCLLimitWithError:"), &failure);
            if (failure) return finish(NO, failure, @"read limit", error, size);
            unsigned long long on = ((unsigned long long(*)(id, SEL, NSError **))objc_msgSend)(c, sel_registerName("isMCLCurrentlyEnabled:"), &failure);
            if (failure) return finish(NO, failure, @"read limit state", error, size);
            unsigned long long optimized = ((unsigned long long(*)(id, SEL, NSError **))objc_msgSend)(c, sel_registerName("isSmartChargingCurrentlyEnabled:"), &failure);
            if (failure) return finish(NO, failure, @"read optimized charging", error, size);
            *limit = value;
            *limit_on = on == 1;
            *optimized_on = optimized == 1;
            return true;
        } @catch (NSException *exception) {
            describe(error, size, exception.reason);
            return false;
        }
    }
}

bool pixelcap_limit_set(int limit, char *error, size_t size) {
    @autoreleasepool {
        id c = client();
        if (!c) { describe(error, size, gProblem); return false; }
        if (limit < 80 || limit > 100) { describe(error, size, @"limit must be 80 to 100"); return false; }
        @try {
            NSError *failure = nil;
            BOOL ok = ((BOOL(*)(id, SEL, unsigned char, NSError **))objc_msgSend)(c, sel_registerName("setMCLLimit:error:"), (unsigned char)limit, &failure);
            return finish(ok, failure, @"set limit", error, size);
        } @catch (NSException *exception) {
            describe(error, size, exception.reason);
            return false;
        }
    }
}

bool pixelcap_limit_clear(char *error, size_t size) {
    return perform(sel_registerName("disableMCL:"), error, size);
}

bool pixelcap_optimized_set(bool on, char *error, size_t size) {
    return perform(sel_registerName(on ? "enableSmartCharging:" : "disableSmartCharging:"), error, size);
}

bool pixelcap_limit_enable_available(void) {
    @autoreleasepool {
        return client() != nil && gEnableMCLAvailable;
    }
}

bool pixelcap_limit_enable(char *error, size_t size) {
    @autoreleasepool {
        if (!client()) { describe(error, size, gProblem); return false; }
        if (!gEnableMCLAvailable) { describe(error, size, @"enableMCL: is missing or has changed"); return false; }
        return perform(sel_registerName("enableMCL:"), error, size);
    }
}
