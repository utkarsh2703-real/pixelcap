// Root LaunchDaemon for manual charge limits below 80% on macOS 27.
// Started on demand by launchd over Mach service com.pixelcap.helper and exits when idle.
#include <CoreFoundation/CoreFoundation.h>
#include <SystemConfiguration/SystemConfiguration.h>
#include <dispatch/dispatch.h>
#include <errno.h>
#include <notify.h>
#include <signal.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include <xpc/xpc.h>

#include "PixelCapBridge.h"

enum { kIdleTimeoutSeconds = 30 };

static dispatch_queue_t gQueue = NULL;
static dispatch_source_t gIdleTimer = NULL;
static bool gRemoving = false;

static void reset_idle_timer(void) {
    if (!gIdleTimer || gRemoving) return;
    dispatch_source_set_timer(
        gIdleTimer,
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)kIdleTimeoutSeconds * (int64_t)NSEC_PER_SEC),
        DISPATCH_TIME_FOREVER,
        1 * NSEC_PER_SEC
    );
}

static bool peer_is_authorized(xpc_connection_t peer) {
    uid_t peer_uid = xpc_connection_get_euid(peer);
    if (peer_uid == 0) return true;
    uid_t console_uid = 0;
    CFStringRef user = SCDynamicStoreCopyConsoleUser(NULL, &console_uid, NULL);
    bool has_console = false;
    if (user) {
        has_console = !CFEqual(user, CFSTR("loginwindow"));
        CFRelease(user);
    }
    return pixelcap_helper_peer_allowed(peer_uid, has_console, console_uid);
}

static bool apply_low_limit(int limit, char *error, size_t size) {
    if (geteuid() != 0) {
        strlcpy(error, "helper is not running as root", size);
        return false;
    }
    if (pixelcap_macos_major_version() != 27) {
        strlcpy(error, "limits below 80 require macOS 27", size);
        return false;
    }

    CFStringRef domain = CFSTR("com.apple.smartcharging.topoffprotection");
    int feature_state = 1;
    CFNumberRef state_num = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &feature_state);
    CFNumberRef limit_num = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &limit);
    if (!state_num || !limit_num) {
        if (state_num) CFRelease(state_num);
        if (limit_num) CFRelease(limit_num);
        strlcpy(error, "failed to allocate preference numbers", size);
        return false;
    }

    CFPreferencesSetValue(CFSTR("MCLFeatureState"), state_num, domain,
                          kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSetValue(CFSTR("mclLimitValue"), limit_num, domain,
                          kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFRelease(state_num);
    CFRelease(limit_num);

    if (!CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)) {
        strlcpy(error, "failed to synchronize preferences", size);
        return false;
    }
    if (notify_post("com.apple.smartcharging.defaultschanged") != NOTIFY_STATUS_OK) {
        strlcpy(error, "failed to post defaults notification", size);
        return false;
    }
    return true;
}

static bool remove_fixed_paths(char *error, size_t size) {
    if (geteuid() != 0) {
        strlcpy(error, "helper is not running as root", size);
        return false;
    }
    bool ok = true;
    if (unlink(PIXELCAP_HELPER_PLIST_PATH) != 0 && errno != ENOENT) {
        strlcpy(error, "failed to remove launch daemon plist", size);
        ok = false;
    }
    if (unlink(PIXELCAP_HELPER_PATH) != 0 && errno != ENOENT) {
        if (ok) strlcpy(error, "failed to remove helper binary", size);
        ok = false;
    }
    return ok;
}

static void bootout_self(void) {
    char *const argv[] = { "/bin/launchctl", "bootout", "system/" PIXELCAP_HELPER_SERVICE, NULL };
    char *const envp[] = { "PATH=/usr/bin:/bin:/usr/sbin:/sbin", NULL };
    pid_t pid = 0;
    if (posix_spawn(&pid, "/bin/launchctl", NULL, NULL, argv, envp) == 0) {
        int status = 0;
        waitpid(pid, &status, 0);
    }
    _exit(0);
}

static void send_error(xpc_connection_t peer, xpc_object_t event, const char *message) {
    xpc_object_t reply = xpc_dictionary_create_reply(event);
    if (!reply) return;
    xpc_dictionary_set_bool(reply, "ok", false);
    xpc_dictionary_set_string(reply, "error", message ? message : "request failed");
    xpc_connection_send_message(peer, reply);
    xpc_release(reply);
}

static void handle_message(xpc_connection_t peer, xpc_object_t event) {
    xpc_transaction_begin();
    reset_idle_timer();

    if (gRemoving) {
        send_error(peer, event, "helper is removing itself");
        xpc_transaction_end();
        return;
    }
    if (!peer_is_authorized(peer)) {
        send_error(peer, event, "unauthorized");
        xpc_connection_cancel(peer);
        xpc_transaction_end();
        return;
    }

    pixelcap_helper_request_t req = pixelcap_helper_parse_request(event);
    if (req.op == PIXELCAP_HELPER_OP_INVALID) {
        send_error(peer, event, req.error);
        xpc_transaction_end();
        return;
    }

    xpc_object_t reply = xpc_dictionary_create_reply(event);
    if (!reply) {
        xpc_transaction_end();
        return;
    }

    char err[128] = {0};
    switch (req.op) {
    case PIXELCAP_HELPER_OP_VERSION:
        xpc_dictionary_set_bool(reply, "ok", true);
        xpc_dictionary_set_int64(reply, "version", PIXELCAP_HELPER_VERSION);
        xpc_connection_send_message(peer, reply);
        xpc_release(reply);
        xpc_transaction_end();
        return;

    case PIXELCAP_HELPER_OP_SET:
        if (apply_low_limit(req.limit, err, sizeof(err))) {
            xpc_dictionary_set_bool(reply, "ok", true);
        } else {
            xpc_dictionary_set_bool(reply, "ok", false);
            xpc_dictionary_set_string(reply, "error", err);
        }
        xpc_connection_send_message(peer, reply);
        xpc_release(reply);
        xpc_transaction_end();
        return;

    case PIXELCAP_HELPER_OP_REMOVE:
        if (!remove_fixed_paths(err, sizeof(err))) {
            xpc_dictionary_set_bool(reply, "ok", false);
            xpc_dictionary_set_string(reply, "error", err);
            xpc_connection_send_message(peer, reply);
            xpc_release(reply);
            xpc_transaction_end();
            return;
        }
        gRemoving = true;
        if (gIdleTimer) dispatch_source_cancel(gIdleTimer);
        xpc_dictionary_set_bool(reply, "ok", true);
        xpc_connection_send_message(peer, reply);
        xpc_release(reply);
        // Flush the reply to the caller before launchctl bootout sends SIGTERM.
        xpc_connection_send_barrier(peer, ^{
            bootout_self();
        });
        return;

    case PIXELCAP_HELPER_OP_INVALID:
        xpc_release(reply);
        xpc_transaction_end();
        return;
    }
}

static void handle_peer(xpc_connection_t peer) {
    xpc_connection_set_target_queue(peer, gQueue);
    xpc_connection_set_event_handler(peer, ^(xpc_object_t event) {
        if (xpc_get_type(event) == XPC_TYPE_ERROR) {
            xpc_connection_cancel(peer);
            return;
        }
        handle_message(peer, event);
    });
    xpc_connection_resume(peer);
}

int main(void) {
    signal(SIGPIPE, SIG_IGN);
    gQueue = dispatch_queue_create("com.pixelcap.helper.main", DISPATCH_QUEUE_SERIAL);

    gIdleTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gQueue);
    dispatch_source_set_event_handler(gIdleTimer, ^{
        if (!gRemoving) _exit(0);
    });
    reset_idle_timer();
    dispatch_resume(gIdleTimer);

    xpc_connection_t listener = xpc_connection_create_mach_service(
        PIXELCAP_HELPER_SERVICE, gQueue, XPC_CONNECTION_MACH_SERVICE_LISTENER
    );
    if (!listener) return 1;

    xpc_connection_set_event_handler(listener, ^(xpc_object_t event) {
        if (xpc_get_type(event) == XPC_TYPE_CONNECTION) {
            reset_idle_timer();
            handle_peer((xpc_connection_t)event);
        } else if (event == XPC_ERROR_CONNECTION_INVALID) {
            _exit(1);
        }
    });
    xpc_connection_resume(listener);
    dispatch_main();
}
