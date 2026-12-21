// Shared XPC protocol validation and timeout-bounded client for PixelCapHelper.
#include <dispatch/dispatch.h>
#include <limits.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>

#include "PixelCapBridge.h"

static void set_error(char *error, size_t size, const char *message) {
    if (error && size) strlcpy(error, message ? message : "unknown error", size);
}

int pixelcap_parse_major_version(const char *version) {
    if (!version || version[0] < '0' || version[0] > '9') return 0;
    char *end = NULL;
    long major = strtol(version, &end, 10);
    if (end == version || (*end != '.' && *end != '\0') || major <= 0 || major > INT_MAX) return 0;
    return (int)major;
}

int pixelcap_macos_major_version(void) {
    char buf[64] = {0};
    size_t len = sizeof(buf) - 1;
    if (sysctlbyname("kern.osproductversion", buf, &len, NULL, 0) != 0) return 0;
    buf[sizeof(buf) - 1] = '\0';
    return pixelcap_parse_major_version(buf);
}

bool pixelcap_helper_peer_allowed(uid_t peer_uid, bool has_console_user, uid_t console_uid) {
    if (peer_uid == 0) return true;
    return has_console_user && peer_uid == console_uid;
}

pixelcap_helper_request_t pixelcap_helper_parse_request(xpc_object_t message) {
    pixelcap_helper_request_t req;
    memset(&req, 0, sizeof(req));
    req.op = PIXELCAP_HELPER_OP_INVALID;

    if (!message || xpc_get_type(message) != XPC_TYPE_DICTIONARY) {
        strlcpy(req.error, "request must be a dictionary", sizeof(req.error));
        return req;
    }

    xpc_object_t op_val = xpc_dictionary_get_value(message, "op");
    if (!op_val || xpc_get_type(op_val) != XPC_TYPE_STRING) {
        strlcpy(req.error, "missing or invalid op", sizeof(req.error));
        return req;
    }
    const char *op = xpc_string_get_string_ptr(op_val);
    if (!op) {
        strlcpy(req.error, "missing op", sizeof(req.error));
        return req;
    }

    size_t count = xpc_dictionary_get_count(message);
    if (strcmp(op, "version") == 0) {
        if (count != 1) {
            strlcpy(req.error, "unexpected keys for version", sizeof(req.error));
            return req;
        }
        req.op = PIXELCAP_HELPER_OP_VERSION;
        return req;
    }
    if (strcmp(op, "remove") == 0) {
        if (count != 1) {
            strlcpy(req.error, "unexpected keys for remove", sizeof(req.error));
            return req;
        }
        req.op = PIXELCAP_HELPER_OP_REMOVE;
        return req;
    }
    if (strcmp(op, "set") == 0) {
        if (count != 2) {
            strlcpy(req.error, "unexpected keys for set", sizeof(req.error));
            return req;
        }
        xpc_object_t limit_val = xpc_dictionary_get_value(message, "limit");
        if (!limit_val || xpc_get_type(limit_val) != XPC_TYPE_INT64) {
            strlcpy(req.error, "limit must be an integer", sizeof(req.error));
            return req;
        }
        int64_t limit = xpc_int64_get_value(limit_val);
        if (limit < 10 || limit > 79) {
            strlcpy(req.error, "limit must be 10 to 79", sizeof(req.error));
            return req;
        }
        req.op = PIXELCAP_HELPER_OP_SET;
        req.limit = (int)limit;
        return req;
    }

    strlcpy(req.error, "unknown op", sizeof(req.error));
    return req;
}

typedef struct {
    pthread_mutex_t lock;
    dispatch_semaphore_t sem;
    xpc_object_t reply;
    bool caller_done;
    int refs;
} HelperCallState;

static void release_call_state(HelperCallState *state) {
    pthread_mutex_lock(&state->lock);
    int remaining = --state->refs;
    xpc_object_t leftover = NULL;
    if (remaining == 0) {
        leftover = state->reply;
        state->reply = NULL;
    }
    pthread_mutex_unlock(&state->lock);
    if (remaining == 0) {
        if (leftover) xpc_release(leftover);
        dispatch_release(state->sem);
        pthread_mutex_destroy(&state->lock);
        free(state);
    }
}

pixelcap_helper_status_t pixelcap_helper_send_connection(
    xpc_connection_t connection,
    xpc_object_t request,
    uint64_t timeout_ms,
    xpc_object_t *reply_out,
    char *error,
    size_t error_size
) {
    if (reply_out) *reply_out = NULL;
    if (!connection || !request) {
        set_error(error, error_size, "invalid helper request");
        return PIXELCAP_HELPER_UNAVAILABLE;
    }

    HelperCallState *state = calloc(1, sizeof(HelperCallState));
    if (!state) {
        set_error(error, error_size, "out of memory");
        return PIXELCAP_HELPER_UNAVAILABLE;
    }
    pthread_mutex_init(&state->lock, NULL);
    state->sem = dispatch_semaphore_create(0);
    state->refs = 2;

    dispatch_queue_t reply_queue = dispatch_queue_create("com.pixelcap.helper.reply", DISPATCH_QUEUE_SERIAL);
    xpc_connection_set_event_handler(connection, ^(xpc_object_t event) {
        (void)event;
    });
    xpc_connection_resume(connection);

    xpc_connection_send_message_with_reply(connection, request, reply_queue, ^(xpc_object_t obj) {
        pthread_mutex_lock(&state->lock);
        if (!state->caller_done && obj) {
            state->reply = xpc_retain(obj);
        }
        pthread_mutex_unlock(&state->lock);
        dispatch_semaphore_signal(state->sem);
        release_call_state(state);
    });

    uint64_t clamped_ms = timeout_ms > 300000 ? 300000 : timeout_ms;
    dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, (int64_t)clamped_ms * (int64_t)NSEC_PER_MSEC);
    long timed_out = dispatch_semaphore_wait(state->sem, deadline);
    xpc_connection_cancel(connection);

    pthread_mutex_lock(&state->lock);
    state->caller_done = true;
    xpc_object_t reply = state->reply;
    state->reply = NULL;
    pthread_mutex_unlock(&state->lock);

    dispatch_release(reply_queue);
    release_call_state(state);

    if (timed_out != 0) {
        if (reply) xpc_release(reply);
        set_error(error, error_size, "helper timed out");
        return PIXELCAP_HELPER_TIMEOUT;
    }
    if (!reply || xpc_get_type(reply) == XPC_TYPE_ERROR) {
        const char *desc = reply ? xpc_dictionary_get_string(reply, XPC_ERROR_KEY_DESCRIPTION) : NULL;
        set_error(error, error_size, desc ? desc : "helper unavailable");
        if (reply) xpc_release(reply);
        return PIXELCAP_HELPER_UNAVAILABLE;
    }
    if (xpc_get_type(reply) != XPC_TYPE_DICTIONARY) {
        xpc_release(reply);
        set_error(error, error_size, "unexpected helper reply");
        return PIXELCAP_HELPER_REFUSED;
    }

    xpc_object_t ok_val = xpc_dictionary_get_value(reply, "ok");
    if (!ok_val || xpc_get_type(ok_val) != XPC_TYPE_BOOL || !xpc_bool_get_value(ok_val)) {
        xpc_object_t err_val = xpc_dictionary_get_value(reply, "error");
        const char *msg = (err_val && xpc_get_type(err_val) == XPC_TYPE_STRING)
            ? xpc_string_get_string_ptr(err_val) : NULL;
        set_error(error, error_size, msg ? msg : "helper refused request");
        xpc_release(reply);
        return PIXELCAP_HELPER_REFUSED;
    }

    if (reply_out) {
        *reply_out = reply;
    } else {
        xpc_release(reply);
    }
    return PIXELCAP_HELPER_OK;
}

static pixelcap_helper_status_t send_mach(
    xpc_object_t request,
    uint64_t timeout_ms,
    xpc_object_t *reply_out,
    char *error,
    size_t error_size
) {
    dispatch_queue_t queue = dispatch_queue_create("com.pixelcap.helper.client", DISPATCH_QUEUE_SERIAL);
    xpc_connection_t conn = xpc_connection_create_mach_service(
        PIXELCAP_HELPER_SERVICE, queue, XPC_CONNECTION_MACH_SERVICE_PRIVILEGED
    );
    dispatch_release(queue);
    if (!conn) {
        set_error(error, error_size, "failed to create helper connection");
        return PIXELCAP_HELPER_UNAVAILABLE;
    }
    pixelcap_helper_status_t status = pixelcap_helper_send_connection(
        conn, request, timeout_ms, reply_out, error, error_size
    );
    xpc_release(conn);
    return status;
}

pixelcap_helper_status_t pixelcap_helper_version(int64_t *version, uint64_t timeout_ms, char *error, size_t size) {
    xpc_object_t req = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_string(req, "op", "version");
    xpc_object_t reply = NULL;
    pixelcap_helper_status_t status = send_mach(req, timeout_ms, &reply, error, size);
    xpc_release(req);
    if (status != PIXELCAP_HELPER_OK) return status;

    xpc_object_t ver_val = xpc_dictionary_get_value(reply, "version");
    if (!ver_val || xpc_get_type(ver_val) != XPC_TYPE_INT64) {
        xpc_release(reply);
        set_error(error, size, "invalid helper version reply");
        return PIXELCAP_HELPER_REFUSED;
    }
    if (version) *version = xpc_int64_get_value(ver_val);
    xpc_release(reply);
    return PIXELCAP_HELPER_OK;
}

pixelcap_helper_status_t pixelcap_helper_set_limit(int limit, uint64_t timeout_ms, char *error, size_t size) {
    if (limit < 10 || limit > 79) {
        set_error(error, size, "limit must be 10 to 79");
        return PIXELCAP_HELPER_REFUSED;
    }
    xpc_object_t req = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_string(req, "op", "set");
    xpc_dictionary_set_int64(req, "limit", limit);
    pixelcap_helper_status_t status = send_mach(req, timeout_ms, NULL, error, size);
    xpc_release(req);
    return status;
}

pixelcap_helper_status_t pixelcap_helper_remove(uint64_t timeout_ms, char *error, size_t size) {
    xpc_object_t req = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_string(req, "op", "remove");
    pixelcap_helper_status_t status = send_mach(req, timeout_ms, NULL, error, size);
    xpc_release(req);
    return status;
}
