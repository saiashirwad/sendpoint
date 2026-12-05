#ifndef SENDPOINT_BRIDGE_H
#define SENDPOINT_BRIDGE_H

#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum {
  SP_EVT_NONE = 0,
  SP_EVT_HOTKEY = 1,
  SP_EVT_KEY_PROBLEM = 2,
  SP_EVT_VOICE_STATE = 3,
  SP_EVT_SPEECH_FINAL = 4,
  SP_EVT_ANNOTATE_DONE = 5,
  SP_EVT_ANNOTATE_CANCEL = 6,
  SP_EVT_ANNOTATE_ERROR = 7,
};

typedef struct {
  int32_t kind;
  int32_t arg1;
  int32_t arg2;
  char *text;
} sp_evt_t;

typedef struct {
  sp_evt_t *buf;
  size_t cap;
  size_t head;
  size_t len;
  pthread_mutex_t mu;
} sp_evt_queue_t;

void sp_evt_queue_init(sp_evt_queue_t *q);
void sp_evt_queue_destroy(sp_evt_queue_t *q);
bool sp_evt_queue_push(sp_evt_queue_t *q, int32_t kind, int32_t arg1,
                       int32_t arg2, const char *text);
bool sp_evt_queue_pop(sp_evt_queue_t *q, sp_evt_t *out);

void sp_evt_push(int32_t kind, int32_t arg1, int32_t arg2, const char *text);

extern void *objc2_cstr_to_bytes(const char *utf8);
extern int32_t objc2_gil_release(void);
extern void objc2_gil_restore(int32_t token);

#endif
