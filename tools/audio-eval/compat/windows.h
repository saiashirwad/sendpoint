// The Win32 names moon-silero-vad's ort_probe.c uses, on POSIX, so its
// unmodified ONNX Runtime scorer builds on macOS. Found through CPATH.
// ORTCHAR_T is char here and wchar_t there, so "wide" paths stay UTF-8 bytes.
#pragma once
#include <dlfcn.h>
#include <errno.h>
#include <math.h>
#include <pthread.h>
#include <string.h>
#include <wchar.h>

#define __stdcall
#define CP_UTF8 65001
#define MB_ERR_INVALID_CHARS 8

typedef void *HMODULE;
typedef void *FARPROC;
typedef const char *LPCCH;
typedef pthread_mutex_t CRITICAL_SECTION;

static inline void InitializeCriticalSection(CRITICAL_SECTION *m) {
  // Win32 critical sections are recursive.
  pthread_mutexattr_t a;
  pthread_mutexattr_init(&a);
  pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE);
  pthread_mutex_init(m, &a);
  pthread_mutexattr_destroy(&a);
}
static inline void EnterCriticalSection(CRITICAL_SECTION *m) {
  pthread_mutex_lock(m);
}
static inline void LeaveCriticalSection(CRITICAL_SECTION *m) {
  pthread_mutex_unlock(m);
}
static inline void DeleteCriticalSection(CRITICAL_SECTION *m) {
  pthread_mutex_destroy(m);
}

static inline HMODULE LoadLibraryW(const wchar_t *path) {
  return dlopen((const char *)path, RTLD_NOW | RTLD_LOCAL);
}
static inline FARPROC GetProcAddress(HMODULE dll, const char *name) {
  return dlsym(dll, name);
}
static inline int FreeLibrary(HMODULE dll) { return dlclose(dll) == 0; }
static inline int GetLastError(void) { return errno ? errno : 1; }

// The caller allocates one wchar_t per byte, plus a terminator, then writes
// L'\0' at index `len`; the copied bytes need their own terminator.
static inline int MultiByteToWideChar(int page, int flags, LPCCH bytes, int len,
                                      wchar_t *out, int cap) {
  (void)page, (void)flags, (void)cap;
  if (out) {
    memcpy(out, bytes, (size_t)len);
    ((char *)out)[len] = 0;
  }
  return len;
}
