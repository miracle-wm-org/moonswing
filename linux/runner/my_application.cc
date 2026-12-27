#include "my_application.h"

#include <epoxy/egl.h>
#include <epoxy/gl.h>
#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Looks up, while a GL context is current, the GL functions the engine frees a
// closed window's framebuffers with.
//
// The engine frees them on this thread with no context current (since
// flutter#198295 removed the one GTK's thread used to hold). libepoxy looks a
// function up the first time it is called, and aborts the process if there is
// no context to ask — so the first window to close took the whole shell with
// it, unless some view had been resized before then. Once looked up, the call
// is a harmless no-op. Remove this once the engine makes its own context
// current there.
static void resolve_gl_delete_functions() {
#ifdef GDK_WINDOWING_WAYLAND
  GdkDisplay* gdk_display = gdk_display_get_default();
  if (!GDK_IS_WAYLAND_DISPLAY(gdk_display)) {
    return;
  }
  // The same display the engine opens, and so never terminated here.
  EGLDisplay display = eglGetDisplay(reinterpret_cast<EGLNativeDisplayType>(
      gdk_wayland_display_get_wl_display(gdk_display)));
  if (display == EGL_NO_DISPLAY ||
      !eglInitialize(display, nullptr, nullptr) ||
      !eglBindAPI(EGL_OPENGL_ES_API)) {
    return;
  }

  const EGLint config_attributes[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
                                      EGL_NONE};
  EGLConfig config;
  EGLint config_count = 0;
  if (!eglChooseConfig(display, config_attributes, &config, 1, &config_count) ||
      config_count == 0) {
    return;
  }
  const EGLint context_attributes[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
  EGLContext context =
      eglCreateContext(display, config, EGL_NO_CONTEXT, context_attributes);
  if (context == EGL_NO_CONTEXT) {
    return;
  }
  if (eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context)) {
    glDeleteFramebuffers(0, nullptr);
    glDeleteTextures(0, nullptr);
    glDeleteRenderbuffers(0, nullptr);
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
  }
  eglDestroyContext(display, context);
#endif
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "multiple_windows");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "multiple_windows");
  }

  gtk_window_set_default_size(window, 1280, 720);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  // Skia, not Impeller, and this is the single highest-impact line in the
  // shell.
  //
  // Impeller's GLES backend is the engine's default on Linux, and on this
  // shell it is catastrophic. It encodes every draw as an individual GL
  // operation through its reactor — profiled on a live miracle session, an
  // *idle* shell with nothing on screen but the bar and its ticking clock
  // issued ~574 `ReactorGLES::Operation`s per frame (38,486 across 67 frames)
  // and spent 55.9 ms per frame on the raster thread. With the pointer moving
  // it fell to 6.5 fps. The UI thread was at 1.8 ms throughout: none of this
  // is Dart-side work, and no amount of repaint containment reaches it.
  //
  // The same build with Impeller off rasters the same idle frame in 17.1 ms
  // (p90 23.3 against 67.6) and scrolls the settings pane at 22.8 fps, and
  // `ReactorGLES` disappears from the timeline entirely.
  //
  // Why a compiled-in default rather than a flag anyone has to remember: this
  // is what makes the *shipped* artifact fast. `flutter run`'s own
  // `--enable-impeller` arrives as a `FLUTTER_ENGINE_SWITCH_*` environment
  // variable, so the snap and a `make install` build would both have kept the
  // slow default however carefully a developer invoked the tool.
  //
  // MOONSWING_IMPELLER=1 turns it back on, which is how the comparison
  // above is reproduced and how this decision gets revisited: Impeller's GLES
  // backend is under active development, and the machine this was measured on
  // has both an Intel iGPU and a discrete Radeon, so the fault may be in which
  // context it lands on rather than in Impeller everywhere.
  const gchar* impeller = g_getenv("MOONSWING_IMPELLER");
  gboolean enable_impeller =
      impeller != nullptr && g_strcmp0(impeller, "") != 0 &&
      g_strcmp0(impeller, "0") != 0;
  fl_dart_project_set_enable_impeller(project, enable_impeller);

  resolve_gl_delete_functions();

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
