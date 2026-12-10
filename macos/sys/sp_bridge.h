#ifndef SENDPOINT_BRIDGE_H
#define SENDPOINT_BRIDGE_H

#include <stdint.h>

enum {
  SP_EVT_NONE = 0,
  SP_EVT_HOTKEY = 1,
  SP_EVT_KEY_PROBLEM = 2,
  SP_EVT_VOICE_STATE = 3,
  SP_EVT_SPEECH_FINAL = 4,
  SP_EVT_SPEECH_FAILED = 5,
  /* One closed part of a running take: arg1 take, arg2 (index << 1) | heard,
     text "<frame its cut landed on>\x1f<transcript>". */
  SP_EVT_SPEECH_PART = 6,
  /* A spooled take decoded at launch: arg1 1 (0: no voice model), arg2 heard,
     text the parts joined by the unit separator. */
  SP_EVT_RECOVERED = 7,
};

/* SP_EVT_SPEECH_FAILED reasons (arg2). */
enum {
  SP_FAIL_MIC = 1,
  SP_FAIL_MODEL = 2,
};

void sp_evt_push(int32_t kind, int32_t arg1, int32_t arg2, const char *text);

extern void *objc2_cstr_to_bytes(const char *utf8);
extern int32_t objc2_gil_release(void);
extern void objc2_gil_restore(int32_t token);
extern void *objc2_mtq_retain(void *raw_q);
extern void objc2_mtq_release(void *raw_q);
extern int32_t objc2_mtq_push(void *raw_q, int32_t kind, int32_t arg1,
                              int32_t arg2, const char *utf8_or_null);

#endif
