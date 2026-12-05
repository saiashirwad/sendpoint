/* Standalone AddressSanitizer + UBSan stress test for the C event queue. */

#include "sp_bridge.h"

#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
  sp_evt_queue_t *q;
  int32_t thread_id;
  int32_t count;
} producer_arg_t;

static void *producer_fn(void *arg) {
  producer_arg_t *p = (producer_arg_t *)arg;
  char msg[64];
  for (int32_t i = 0; i < p->count; i++) {
    snprintf(msg, sizeof(msg), "t%d-e%d", p->thread_id, i);
    bool ok = sp_evt_queue_push(p->q, SP_EVT_SPEECH_FINAL, p->thread_id, i, msg);
    assert(ok);
  }
  return NULL;
}

static void test_grow_and_wrap(void) {
  sp_evt_queue_t q;
  sp_evt_queue_init(&q);

  /* Push 40, pop 30 so head is non-zero, then push 2000 to force wrap + multiple grows. */
  for (int32_t i = 0; i < 40; i++) {
    assert(sp_evt_queue_push(&q, SP_EVT_HOTKEY, i, 1, NULL));
  }
  for (int32_t i = 0; i < 30; i++) {
    sp_evt_t ev;
    assert(sp_evt_queue_pop(&q, &ev));
    assert(ev.kind == SP_EVT_HOTKEY && ev.arg1 == i && ev.text == NULL);
  }
  for (int32_t i = 40; i < 2040; i++) {
    char buf[32];
    snprintf(buf, sizeof(buf), "msg-%d", i);
    assert(sp_evt_queue_push(&q, SP_EVT_KEY_PROBLEM, i, i * 2, buf));
  }
  for (int32_t i = 30; i < 2040; i++) {
    sp_evt_t ev;
    assert(sp_evt_queue_pop(&q, &ev));
    assert(ev.arg1 == i);
    if (i >= 40) {
      char expected[32];
      snprintf(expected, sizeof(expected), "msg-%d", i);
      assert(ev.text != NULL && strcmp(ev.text, expected) == 0);
      free(ev.text);
    }
  }
  sp_evt_t empty;
  assert(!sp_evt_queue_pop(&q, &empty));
  sp_evt_queue_destroy(&q);
}

static void test_mpsc_no_drops(void) {
  sp_evt_queue_t q;
  sp_evt_queue_init(&q);

  const int num_threads = 4;
  const int per_thread = 500;
  pthread_t threads[4];
  producer_arg_t args[4];
  for (int t = 0; t < num_threads; t++) {
    args[t].q = &q;
    args[t].thread_id = t;
    args[t].count = per_thread;
    assert(pthread_create(&threads[t], NULL, producer_fn, &args[t]) == 0);
  }
  for (int t = 0; t < num_threads; t++) {
    pthread_join(threads[t], NULL);
  }

  int seen[4] = {0, 0, 0, 0};
  int total = 0;
  sp_evt_t ev;
  while (sp_evt_queue_pop(&q, &ev)) {
    assert(ev.kind == SP_EVT_SPEECH_FINAL);
    assert(ev.arg1 >= 0 && ev.arg1 < num_threads);
    assert(ev.arg2 == seen[ev.arg1]);
    seen[ev.arg1]++;
    free(ev.text);
    total++;
  }
  assert(total == num_threads * per_thread);
  sp_evt_queue_destroy(&q);
}

int main(void) {
  test_grow_and_wrap();
  test_mpsc_no_drops();
  printf("C stub ASan event queue tests: passed\n");
  return 0;
}
