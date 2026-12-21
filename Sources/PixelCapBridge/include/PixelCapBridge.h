#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>
#include <xpc/xpc.h>

// macOS's own charge limit, reached through the private PowerUI framework.
// The framework is loaded at run time and every method's signature is checked
// before use. Functions return false on failure and describe it in `error`.
bool pixelcap_limit_available(char *error, size_t size);
bool pixelcap_limit_read(int *limit, bool *limit_on, bool *optimized_on, char *error, size_t size);
bool pixelcap_limit_set(int limit, char *error, size_t size);
bool pixelcap_limit_clear(char *error, size_t size);
bool pixelcap_optimized_set(bool on, char *error, size_t size);

// Separate from pixelcap_limit_available: a missing enableMCL: only disables
// manual limits below 80%, rather than making the whole app UNSUPPORTED.
bool pixelcap_limit_enable_available(void);
bool pixelcap_limit_enable(char *error, size_t size);

// Battery temperature in °C from the SMC. Read-only; needs no privileges.
bool pixelcap_battery_temperature(double *celsius);

// macOS major version read from kern.osproductversion (0 on error).
int pixelcap_macos_major_version(void);
int pixelcap_parse_major_version(const char *version);

// Root helper protocol shared between PixelCapHelper and the app client.
#define PIXELCAP_HELPER_SERVICE "com.pixelcap.helper"
#define PIXELCAP_HELPER_VERSION 1
#define PIXELCAP_HELPER_PATH "/Library/PrivilegedHelperTools/com.pixelcap.helper"
#define PIXELCAP_HELPER_PLIST_PATH "/Library/LaunchDaemons/com.pixelcap.helper.plist"

typedef enum {
    PIXELCAP_HELPER_OP_INVALID = 0,
    PIXELCAP_HELPER_OP_VERSION,
    PIXELCAP_HELPER_OP_SET,
    PIXELCAP_HELPER_OP_REMOVE,
} pixelcap_helper_op_t;

typedef struct {
    pixelcap_helper_op_t op;
    int limit;
    char error[128];
} pixelcap_helper_request_t;

// Pure request validation and peer authorization (shared with tests).
pixelcap_helper_request_t pixelcap_helper_parse_request(xpc_object_t message);
bool pixelcap_helper_peer_allowed(uid_t peer_uid, bool has_console_user, uid_t console_uid);

typedef enum {
    PIXELCAP_HELPER_OK = 0,
    PIXELCAP_HELPER_UNAVAILABLE,
    PIXELCAP_HELPER_TIMEOUT,
    PIXELCAP_HELPER_REFUSED,
} pixelcap_helper_status_t;

// Sends a request on an XPC connection with a timeout, cancelling it on finish or timeout.
pixelcap_helper_status_t pixelcap_helper_send_connection(
    xpc_connection_t connection,
    xpc_object_t request,
    uint64_t timeout_ms,
    xpc_object_t *reply,
    char *error,
    size_t error_size
);

pixelcap_helper_status_t pixelcap_helper_version(int64_t *version, uint64_t timeout_ms, char *error, size_t size);
pixelcap_helper_status_t pixelcap_helper_set_limit(int limit, uint64_t timeout_ms, char *error, size_t size);
pixelcap_helper_status_t pixelcap_helper_remove(uint64_t timeout_ms, char *error, size_t size);
