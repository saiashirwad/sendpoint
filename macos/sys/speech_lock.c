// Register objc2's lock hooks before AVAudioEngine can block servicing the
// device. The speech library also works in programs that do not use objc2.
#include <stdint.h>
extern int32_t objc2_gil_release(void);
extern void objc2_gil_restore(int32_t token);
extern void mbt_speech_host_hooks(int32_t (*release)(void), void (*restore)(int32_t));
void mbt_sp_install_speech_hooks(void) {
  mbt_speech_host_hooks(objc2_gil_release, objc2_gil_restore);
}
