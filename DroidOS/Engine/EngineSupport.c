#include "EngineSupport.h"
#include <pthread.h>
#include <stdlib.h>
#include <stdio.h>
#include <os/proc.h>

static pthread_t engine_thread;
static volatile int engine_armed = 0;
static void (*engine_exit_callback)(void) = NULL;

void droidos_exit_trap_install(void (*on_engine_exit)(void)) {
    static int installed = 0;
    engine_exit_callback = on_engine_exit;
    if (installed) {
        return;
    }
    installed = 1;
    atexit_b(^{
        if (engine_armed && pthread_equal(pthread_self(), engine_thread)) {
            fprintf(stderr, "DroidOS: the engine stopped by itself (see the messages above)\n");
            fflush(stderr);
            engine_armed = 0;
            if (engine_exit_callback) {
                engine_exit_callback();
            }
            pthread_exit(NULL);
        }
    });
}

void droidos_exit_trap_arm(void) {
    engine_thread = pthread_self();
    engine_armed = 1;
}

size_t droidos_available_memory(void) {
    return os_proc_available_memory();
}
