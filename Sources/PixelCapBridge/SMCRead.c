// Reads one sensor from the SMC. Only the "key info" and "read" commands exist
// here; nothing in PixelCap writes to the SMC.
#include <IOKit/IOKitLib.h>
#include <string.h>

#include "PixelCapBridge.h"

enum { kSelector = 2, kReadKey = 5, kKeyInfo = 9 };

typedef struct {
    uint32_t key;
    struct { uint8_t major, minor, build, reserved; uint16_t release; } version;
    struct { uint16_t version, length; uint32_t cpu, gpu, memory; } power;
    struct { uint32_t size, type; uint8_t attributes; } info;
    uint8_t result, status, command;
    uint32_t data;
    uint8_t bytes[32];
} Message;

_Static_assert(sizeof(Message) == 80, "the SMC driver expects 80 bytes");

static bool call(io_connect_t connection, const Message *in, Message *out) {
    size_t size = sizeof *out;
    memset(out, 0, size);
    return IOConnectCallStructMethod(connection, kSelector, in, sizeof *in, out, &size) == KERN_SUCCESS && out->result == 0;
}

bool pixelcap_battery_temperature(double *celsius) {
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!service) return false;
    io_connect_t connection = 0;
    kern_return_t opened = IOServiceOpen(service, mach_task_self(), 0, &connection);
    IOObjectRelease(service);
    if (opened != KERN_SUCCESS) return false;

    Message in = {.key = 'TB0T', .command = kKeyInfo}, out;
    bool ok = call(connection, &in, &out) && out.info.type == 'flt ' && out.info.size == 4;
    if (ok) {
        in.info.size = 4;
        in.command = kReadKey;
        ok = call(connection, &in, &out);
    }
    IOServiceClose(connection);
    if (!ok) return false;

    float value;
    memcpy(&value, out.bytes, sizeof value);
    if (!(value > -40 && value < 120)) return false;
    *celsius = value;
    return true;
}
