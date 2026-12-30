#ifndef ENGINE_SUPPORT_H
#define ENGINE_SUPPORT_H

#include <stddef.h>

/// Keeps QEMU's exit() from closing DroidOS: when QEMU calls exit() on its own thread,
/// only that thread ends, and on_engine_exit runs first. UTM uses the same approach.
void droidos_exit_trap_install(void (*on_engine_exit)(void));
/// Call on the QEMU thread, before qemu_init.
void droidos_exit_trap_arm(void);
/// Memory iOS still lets DroidOS use before it closes the app, in bytes (0 if unknown).
size_t droidos_available_memory(void);

#endif
