#pragma once
#include <stdbool.h>
#include <stddef.h>

// macOS's own charge limit, reached through the private PowerUI framework.
// The framework is loaded at run time and every method's signature is checked
// before use. Functions return false on failure and describe it in `error`.
bool pixelcap_limit_available(char *error, size_t size);
bool pixelcap_limit_read(int *limit, bool *limit_on, bool *optimized_on, char *error, size_t size);
bool pixelcap_limit_set(int limit, char *error, size_t size);
bool pixelcap_limit_clear(char *error, size_t size);
bool pixelcap_optimized_set(bool on, char *error, size_t size);

// Battery temperature in °C from the SMC. Read-only; needs no privileges.
bool pixelcap_battery_temperature(double *celsius);
