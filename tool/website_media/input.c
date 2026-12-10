// A virtual pointer and keyboard that stay plugged in for as long as this
// runs, driven by lines on stdin — the hands of tool/website_media/capture.sh.
//
// One-shot tools do not do: `wlrctl pointer click` creates a device per
// command, and a client that only learns of the pointer as that device appears
// never sees the press; `wtype` uploads a keymap of its own, which Flutter
// reads with the seat's, so "moon" arrives as "m112". This uploads the plain US
// layout once and sends its real keycodes.
//
// Commands (coordinates in output pixels; one output is assumed):
//
//   move X Y            jump there
//   glide X Y MS        ease there over MS milliseconds, at 60 steps a second
//   down | up | click   the left button; `click right` for the right one
//   scroll N            N wheel notches, positive down
//   type TEXT           the rest of the line, a key at a time (US layout)
//   key NAME            one of Return Escape Tab BackSpace Down Up Left Right
//   sleep MS
//
// Each command is answered with a line `ok` once it is done, so a script can
// wait for a glide to land before it looks at the screen.
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <time.h>
#include <unistd.h>
#include <sys/mman.h>
#include <linux/input-event-codes.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>
#include "wlr-virtual-pointer-unstable-v1-client-protocol.h"
#include "virtual-keyboard-unstable-v1-client-protocol.h"

static struct zwlr_virtual_pointer_manager_v1 *pointer_manager;
static struct zwp_virtual_keyboard_manager_v1 *keyboard_manager;
static struct wl_seat *seat;
static int out_w = 1920, out_h = 1080;

static void mode(void *d, struct wl_output *o, uint32_t flags, int32_t w, int32_t h, int32_t r) {
  if (flags & WL_OUTPUT_MODE_CURRENT) { out_w = w; out_h = h; }
}
static void geometry(void *d, struct wl_output *o, int32_t x, int32_t y, int32_t pw, int32_t ph,
                     int32_t sp, const char *make, const char *model, int32_t t) {}
static void done(void *d, struct wl_output *o) {}
static void scale(void *d, struct wl_output *o, int32_t f) {}
static const struct wl_output_listener output_listener = {geometry, mode, done, scale};

static void global(void *data, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
  if (!strcmp(iface, zwlr_virtual_pointer_manager_v1_interface.name))
    pointer_manager = wl_registry_bind(r, name, &zwlr_virtual_pointer_manager_v1_interface, 1);
  else if (!strcmp(iface, zwp_virtual_keyboard_manager_v1_interface.name))
    keyboard_manager = wl_registry_bind(r, name, &zwp_virtual_keyboard_manager_v1_interface, 1);
  else if (!strcmp(iface, wl_seat_interface.name) && !seat)
    seat = wl_registry_bind(r, name, &wl_seat_interface, 1);
  else if (!strcmp(iface, wl_output_interface.name)) {
    struct wl_output *o = wl_registry_bind(r, name, &wl_output_interface, 1);
    wl_output_add_listener(o, &output_listener, NULL);
  }
}
static void global_remove(void *d, struct wl_registry *r, uint32_t n) {}
static const struct wl_registry_listener registry_listener = {global, global_remove};

static uint32_t now(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}
static void nap(long ms) {
  struct timespec ts = {ms / 1000, (ms % 1000) * 1000000};
  nanosleep(&ts, NULL);
}

static struct wl_display *display;
static struct zwlr_virtual_pointer_v1 *ptr;
static struct zwp_virtual_keyboard_v1 *kbd;
static double cx, cy;

static void place(double x, double y) {
  cx = x; cy = y;
  zwlr_virtual_pointer_v1_motion_absolute(ptr, now(), (uint32_t)lround(x), (uint32_t)lround(y), out_w, out_h);
  zwlr_virtual_pointer_v1_frame(ptr);
  wl_display_flush(display);
}
static void button(uint32_t code, int pressed) {
  zwlr_virtual_pointer_v1_button(ptr, now(), code, pressed);
  zwlr_virtual_pointer_v1_frame(ptr);
  wl_display_flush(display);
}

// Shift's bit in the keymap below: the first modifier, as in every xkb keymap.
#define SHIFT_MASK 1u

static void press(uint32_t code, int shifted) {
  if (shifted) zwp_virtual_keyboard_v1_modifiers(kbd, SHIFT_MASK, 0, 0, 0);
  zwp_virtual_keyboard_v1_key(kbd, now(), code, WL_KEYBOARD_KEY_STATE_PRESSED);
  wl_display_flush(display);
  nap(25);
  zwp_virtual_keyboard_v1_key(kbd, now(), code, WL_KEYBOARD_KEY_STATE_RELEASED);
  if (shifted) zwp_virtual_keyboard_v1_modifiers(kbd, 0, 0, 0, 0);
  wl_display_flush(display);
}

// A character as the US layout's evdev keycode, and whether it needs Shift.
static int keycode_for(char c, uint32_t *code, int *shifted) {
  static const char *rows[] = {"1234567890-=", "qwertyuiop[]", "asdfghjkl;'", "zxcvbnm,./"};
  static const char *shift_rows[] = {"!@#$%^&*()_+", "QWERTYUIOP{}", "ASDFGHJKL:\"", "ZXCVBNM<>?"};
  static const uint32_t first[] = {KEY_1, KEY_Q, KEY_A, KEY_Z};
  if (c == ' ') { *code = KEY_SPACE; *shifted = 0; return 1; }
  for (int r = 0; r < 4; r++) {
    const char *p = strchr(rows[r], c);
    if (p) { *code = first[r] + (uint32_t)(p - rows[r]); *shifted = 0; return 1; }
    p = strchr(shift_rows[r], c);
    if (p) { *code = first[r] + (uint32_t)(p - shift_rows[r]); *shifted = 1; return 1; }
  }
  return 0;
}

static int keyboard_init(void) {
  struct xkb_context *ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
  struct xkb_rule_names names = {.layout = "us"};
  struct xkb_keymap *keymap = ctx ? xkb_keymap_new_from_names(ctx, &names, 0) : NULL;
  char *text = keymap ? xkb_keymap_get_as_string(keymap, XKB_KEYMAP_FORMAT_TEXT_V1) : NULL;
  if (!text) return 0;
  size_t size = strlen(text) + 1;
  int fd = memfd_create("keymap", MFD_CLOEXEC);
  if (fd < 0 || ftruncate(fd, size) < 0) return 0;
  void *map = mmap(NULL, size, PROT_WRITE, MAP_SHARED, fd, 0);
  if (map == MAP_FAILED) return 0;
  memcpy(map, text, size);
  munmap(map, size);
  kbd = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(keyboard_manager, seat);
  zwp_virtual_keyboard_v1_keymap(kbd, WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1, fd, size);
  close(fd);
  free(text);
  xkb_keymap_unref(keymap);
  xkb_context_unref(ctx);
  return 1;
}

int main(void) {
  display = wl_display_connect(NULL);
  if (!display) { fprintf(stderr, "input: no Wayland display\n"); return 1; }
  struct wl_registry *registry = wl_display_get_registry(display);
  wl_registry_add_listener(registry, &registry_listener, NULL);
  wl_display_roundtrip(display);
  wl_display_roundtrip(display);
  if (!pointer_manager || !keyboard_manager || !seat) {
    fprintf(stderr, "input: the compositor offers no virtual pointer or keyboard\n");
    return 1;
  }
  ptr = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(pointer_manager, seat);
  if (!keyboard_init()) { fprintf(stderr, "input: could not build a US keymap\n"); return 1; }
  wl_display_roundtrip(display);
  cx = out_w / 2.0; cy = out_h / 2.0;

  char line[512];
  while (fgets(line, sizeof line, stdin)) {
    line[strcspn(line, "\n")] = 0;
    char cmd[32] = "", arg[32] = "";
    double a = 0, b = 0, c = 0;
    if (sscanf(line, "%31s", cmd) != 1) continue;
    if (!strcmp(cmd, "move") && sscanf(line, "%*s %lf %lf", &a, &b) == 2) {
      place(a, b);
    } else if (!strcmp(cmd, "glide") && sscanf(line, "%*s %lf %lf %lf", &a, &b, &c) == 3) {
      double x0 = cx, y0 = cy;
      int steps = c / 16.0 < 1 ? 1 : (int)(c / 16.0);
      for (int i = 1; i <= steps; i++) {
        double t = (double)i / steps, e = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2;
        place(x0 + (a - x0) * e, y0 + (b - y0) * e);
        nap(16);
      }
    } else if (!strcmp(cmd, "down") || !strcmp(cmd, "up") || !strcmp(cmd, "click")) {
      sscanf(line, "%*s %31s", arg);
      uint32_t code = !strcmp(arg, "right") ? BTN_RIGHT : BTN_LEFT;
      if (strcmp(cmd, "up")) button(code, 1);
      if (!strcmp(cmd, "click")) nap(60);
      if (strcmp(cmd, "down")) button(code, 0);
    } else if (!strcmp(cmd, "scroll") && sscanf(line, "%*s %lf", &a) == 1) {
      zwlr_virtual_pointer_v1_axis_source(ptr, WL_POINTER_AXIS_SOURCE_WHEEL);
      zwlr_virtual_pointer_v1_axis_discrete(ptr, now(), WL_POINTER_AXIS_VERTICAL_SCROLL,
                                            wl_fixed_from_double(15 * a), (int)a);
      zwlr_virtual_pointer_v1_frame(ptr);
      wl_display_flush(display);
    } else if (!strcmp(cmd, "type")) {
      for (const char *p = line + 4 + (line[4] == ' '); *p; p++) {
        uint32_t code; int shifted;
        if (keycode_for(*p, &code, &shifted)) press(code, shifted);
        nap(90);
      }
    } else if (!strcmp(cmd, "key") && sscanf(line, "%*s %31s", arg) == 1) {
      static const struct { const char *name; uint32_t code; } keys[] = {
        {"Return", KEY_ENTER}, {"Escape", KEY_ESC}, {"Tab", KEY_TAB}, {"BackSpace", KEY_BACKSPACE},
        {"Down", KEY_DOWN}, {"Up", KEY_UP}, {"Left", KEY_LEFT}, {"Right", KEY_RIGHT}};
      int found = 0;
      for (size_t i = 0; i < sizeof keys / sizeof keys[0]; i++)
        if (!strcmp(arg, keys[i].name)) { press(keys[i].code, 0); found = 1; }
      if (!found) fprintf(stderr, "input: no key called %s\n", arg);
    } else if (!strcmp(cmd, "sleep") && sscanf(line, "%*s %lf", &a) == 1) {
      nap((long)a);
    } else {
      fprintf(stderr, "input: ignored: %s\n", line);
    }
    wl_display_dispatch_pending(display);
    puts("ok");
    fflush(stdout);
  }
  zwlr_virtual_pointer_v1_destroy(ptr);
  zwp_virtual_keyboard_v1_destroy(kbd);
  wl_display_roundtrip(display);
  return 0;
}
