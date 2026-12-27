#include <locale.h>

#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <desktop_multi_window/desktop_multi_window_plugin.h>
#include <libayatana-appindicator/app-indicator.h>
#include <libgen.h>
#include <limits.h>
#include <unistd.h>

#include <string>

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


static GtkWidget* g_main_window = nullptr;
static FlMethodChannel* g_tray_channel = nullptr;
static bool g_quitting = false;

static void tray_show_cb(GtkMenuItem*, gpointer) {
  if (!g_main_window) return;
  gtk_widget_show(g_main_window);
  gtk_window_present(GTK_WINDOW(g_main_window));
}

static void tray_start_cb(GtkMenuItem* item, gpointer data) {
  tray_show_cb(item, data);
  if (!g_tray_channel) return;
  fl_method_channel_invoke_method(g_tray_channel, "startRecording", nullptr,
                                  nullptr, nullptr, nullptr);
}

static void tray_quit_cb(GtkMenuItem*, gpointer data) {
  g_quitting = true;
  g_application_quit(G_APPLICATION(data));
}

static gboolean window_delete_cb(GtkWidget* widget, GdkEvent*, gpointer) {
  if (g_quitting) return FALSE;
  gtk_widget_hide(widget);
  return TRUE;
}


static GtkWindow* find_mini_window() {
  GtkWindow* found = nullptr;
  GList* list = gtk_window_list_toplevels();
  for (GList* l = list; l != nullptr; l = l->next) {
    GtkWindow* w = GTK_WINDOW(l->data);
    if (GTK_WIDGET(w) == g_main_window) continue;
    if (!GTK_IS_WINDOW(w) || !gtk_widget_get_realized(GTK_WIDGET(w))) continue;
    if (GTK_IS_APPLICATION_WINDOW(w)) continue;
    const gchar* title = gtk_window_get_title(w);
    if (g_strcmp0(title, "Minutes Recording") != 0) continue;
    found = w;
  }
  g_list_free(list);
  return found;
}

static void mini_channel_cb(FlMethodChannel*, FlMethodCall* call, gpointer) {
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  GtkWindow* mini = find_mini_window();

  if (g_strcmp0(method, "applyMiniChrome") == 0 && mini) {
    int width = 248, height = 40;
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* w = fl_value_lookup_string(args, "width");
      FlValue* h = fl_value_lookup_string(args, "height");
      if (w) width = static_cast<int>(fl_value_get_int(w));
      if (h) height = static_cast<int>(fl_value_get_int(h));
    }
    gtk_window_set_decorated(mini, FALSE);
    gtk_window_set_resizable(mini, FALSE);
    gtk_window_set_keep_above(mini, TRUE);
    gtk_window_set_skip_taskbar_hint(mini, TRUE);
    gtk_window_set_skip_pager_hint(mini, TRUE);
    gtk_window_set_type_hint(mini, GDK_WINDOW_TYPE_HINT_UTILITY);
    gtk_window_set_default_size(mini, width, height);
    gtk_window_resize(mini, width, height);
    GdkDisplay* display = gdk_display_get_default();
    GdkMonitor* monitor = gdk_display_get_primary_monitor(display);
    if (!monitor) monitor = gdk_display_get_monitor(display, 0);
    if (monitor) {
      GdkRectangle area;
      gdk_monitor_get_workarea(monitor, &area);
      gtk_window_move(mini, area.x + area.width - width - 16, area.y + 16);
    }
    gtk_window_present(mini);
  } else if (g_strcmp0(method, "closeMini") == 0 && mini) {
    gtk_window_close(mini);
  } else if (g_strcmp0(method, "beginMiniDrag") == 0 && mini) {
    GdkDisplay* display = gdk_display_get_default();
    GdkSeat* seat = gdk_display_get_default_seat(display);
    GdkDevice* pointer = gdk_seat_get_pointer(seat);
    gint x = 0, y = 0;
    gdk_device_get_position(pointer, nullptr, &x, &y);
    gtk_window_begin_move_drag(mini, 1, x, y, GDK_CURRENT_TIME);
  } else if (g_strcmp0(method, "focusMain") == 0) {
    tray_show_cb(nullptr, nullptr);
  }

  g_autoptr(FlMethodResponse) response =
      FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  fl_method_call_respond(call, response, nullptr);
}

static void setup_mini_channel(FlView* view) {
  FlEngine* engine = fl_view_get_engine(view);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  FlMethodChannel* channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(engine), "speakr/mini_window_native",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, mini_channel_cb, nullptr,
                                            nullptr);
}

static std::string exe_dir() {
  char buf[PATH_MAX];
  ssize_t n = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
  if (n <= 0) return ".";
  buf[n] = 0;
  return std::string(dirname(buf));
}

static void setup_tray(GApplication* application, FlView* view) {
  FlEngine* engine = fl_view_get_engine(view);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_tray_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(engine), "speakr/tray",
      FL_METHOD_CODEC(codec));

  std::string icons = exe_dir() + "/data/icons";
  AppIndicator* indicator = app_indicator_new_with_path(
      "minutes-for-speakr", "minutes-for-speakr",
      APP_INDICATOR_CATEGORY_APPLICATION_STATUS, icons.c_str());
  app_indicator_set_title(indicator, "Minutes for Speakr");
  app_indicator_set_status(indicator, APP_INDICATOR_STATUS_ACTIVE);

  GtkWidget* menu = gtk_menu_new();
  GtkWidget* show = gtk_menu_item_new_with_label("Show Minutes for Speakr");
  GtkWidget* start = gtk_menu_item_new_with_label("Start recording");
  GtkWidget* quit = gtk_menu_item_new_with_label("Quit");
  g_signal_connect(show, "activate", G_CALLBACK(tray_show_cb), nullptr);
  g_signal_connect(start, "activate", G_CALLBACK(tray_start_cb), nullptr);
  g_signal_connect(quit, "activate", G_CALLBACK(tray_quit_cb), application);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), show);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), start);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), quit);
  gtk_widget_show_all(menu);
  app_indicator_set_menu(indicator, GTK_MENU(menu));
  app_indicator_set_secondary_activate_target(indicator, show);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  setlocale(LC_NUMERIC, "C");
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1180, 780);
  GdkGeometry geometry;
  geometry.min_width = 420;
  geometry.min_height = 560;
  gtk_window_set_geometry_hints(window, nullptr, &geometry, GDK_HINT_MIN_SIZE);
  gtk_window_set_icon_name(window, "minutes-for-speakr");

  GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  gtk_widget_show(GTK_WIDGET(header_bar));
  gtk_header_bar_set_title(header_bar, "Minutes for Speakr");
  gtk_header_bar_set_show_close_button(header_bar, TRUE);
  gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  gtk_window_set_title(window, "Minutes for Speakr");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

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

  g_main_window = GTK_WIDGET(window);
  g_signal_connect(window, "delete-event", G_CALLBACK(window_delete_cb),
                   nullptr);
  desktop_multi_window_plugin_set_window_created_callback(
      [](FlPluginRegistry* registry) { fl_register_plugins(registry); });
  setup_tray(application, view);
  setup_mini_channel(view);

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
