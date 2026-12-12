#ifndef SENDPOINT_BRIDGE_H
#define SENDPOINT_BRIDGE_H
#include <stdint.h>
extern void *objc2_cstr_to_bytes(const char *utf8);
extern int32_t objc2_gil_release(void);
extern void objc2_gil_restore(int32_t token);
#endif
