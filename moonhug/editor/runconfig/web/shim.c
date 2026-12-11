// The entry of a browser build. Emscripten owns main and the frame loop, and
// the game is the Odin object, which exports the two calls
// (plugins/engine/standalone_web.odin).
#include <emscripten.h>
#include <stdbool.h>
#include <stdio.h>

extern bool mh_web_start(void);
extern bool mh_web_frame(void);

static void frame(void) {
    if (!mh_web_frame()) emscripten_cancel_main_loop();
}

int main(void) {
    if (!mh_web_start()) {
        puts("the game did not start");
        return 1;
    }
    emscripten_set_main_loop(frame, 0, true);
    return 0;
}
