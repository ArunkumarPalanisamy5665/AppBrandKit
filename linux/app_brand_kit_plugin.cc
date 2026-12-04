#include "include/app_brand_kit/app_brand_kit_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>
#include <gdk/gdk.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif

#include <glib.h>
#include <unistd.h>
#include <filesystem>
#include <fstream>
#include <optional>
#include <string>

#define APP_BRAND_KIT_PLUGIN(obj) \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), app_brand_kit_plugin_get_type(), \
                              AppBrandKitPlugin))

struct _AppBrandKitPlugin {
  GObject parent_instance;
  FlPluginRegistrar* registrar;
  gboolean applied_in_session;
  gchar* active_in_session;
};

G_DEFINE_TYPE(AppBrandKitPlugin, app_brand_kit_plugin, g_object_get_type())

namespace {

std::filesystem::path GetExecutableDir() {
  char buf[4096];
  ssize_t len = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
  if (len <= 0) return std::filesystem::current_path();
  buf[len] = '\0';
  return std::filesystem::path(buf).parent_path();
}

std::string GetExecutableStem() {
  char buf[4096];
  ssize_t len = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
  if (len <= 0) return "app";
  buf[len] = '\0';
  return std::filesystem::path(buf).stem().string();
}

std::filesystem::path GetStateFilePath() {
  const char* cfg = g_get_user_config_dir();
  std::filesystem::path dir =
      std::filesystem::path(cfg ? cfg : ".") / "app_brand_kit";
  std::error_code ec;
  std::filesystem::create_directories(dir, ec);
  return dir / (GetExecutableStem() + ".txt");
}

bool IsValidIconName(const std::string& name) {
  return !name.empty() && name.find('/') == std::string::npos &&
         name.find("..") == std::string::npos;
}

std::optional<std::string> ReadPersistedIcon() {
  std::ifstream in(GetStateFilePath());
  if (!in.is_open()) return std::nullopt;
  std::string line;
  std::getline(in, line);
  while (!line.empty() &&
         (line.back() == '\r' || line.back() == '\n' || line.back() == ' ')) {
    line.pop_back();
  }
  if (!IsValidIconName(line)) return std::nullopt;
  return line;
}

void WritePersistedIcon(const std::optional<std::string>& icon_name) {
  auto path = GetStateFilePath();
  if (!icon_name.has_value() || icon_name->empty()) {
    std::error_code ec;
    std::filesystem::remove(path, ec);
    return;
  }
  std::ofstream out(path, std::ios::trunc);
  if (out.is_open()) {
    out << *icon_name;
  }
}

bool IsX11Session() {
  GdkDisplay* display = gdk_display_get_default();
  if (!display) return false;
#ifdef GDK_WINDOWING_X11
  if (GDK_IS_X11_DISPLAY(display)) return true;
#endif
  return false;
}

bool IsWaylandSession() {
  GdkDisplay* display = gdk_display_get_default();
  if (!display) return false;
#ifdef GDK_WINDOWING_WAYLAND
  if (GDK_IS_WAYLAND_DISPLAY(display)) return true;
#endif
  return false;
}

bool ApplyGtkIcon(FlPluginRegistrar* registrar,
                  const std::optional<std::string>& icon_name,
                  std::string* err) {
  FlView* view = fl_plugin_registrar_get_view(registrar);
  GtkWidget* toplevel = view ? gtk_widget_get_toplevel(GTK_WIDGET(view)) : nullptr;
  if (!toplevel || !GTK_IS_WINDOW(toplevel)) {
    if (err) *err = "Active GTK window not available.";
    return false;
  }

  if (icon_name.has_value() && !IsValidIconName(*icon_name)) {
    if (err) *err = "Invalid Linux icon name: " + *icon_name;
    return false;
  }

  std::string filename =
      (icon_name.has_value() && !icon_name->empty()) ? (*icon_name + ".png")
                                                     : "default.png";
  std::filesystem::path icon_path =
      GetExecutableDir() / "data" / "app_brand_kit" / filename;

  if (!std::filesystem::exists(icon_path)) {
    if (err) {
      *err = "Linux PNG icon not found at: " + icon_path.string() +
             ". Run `dart run app_brand_kit` to bundle alternate Linux PNGs.";
    }
    return false;
  }

  GError* gerr = nullptr;
  gboolean ok = gtk_window_set_icon_from_file(
      GTK_WINDOW(toplevel), icon_path.c_str(), &gerr);
  if (!ok || gerr != nullptr) {
    if (err) {
      *err = gerr ? gerr->message : "gtk_window_set_icon_from_file failed.";
    }
    if (gerr) g_error_free(gerr);
    return false;
  }
  return true;
}

}  // namespace

static void app_brand_kit_plugin_handle_method_call(
    AppBrandKitPlugin* self,
    FlMethodCall* method_call) {
  g_autoptr(FlMethodResponse) response = nullptr;
  const gchar* method = fl_method_call_get_name(method_call);

  if (g_strcmp0(method, "isSupported") == 0) {
    response = FL_METHOD_RESPONSE(
        fl_method_success_response_new(fl_value_new_bool(TRUE)));
  } else if (g_strcmp0(method, "getCapabilities") == 0) {
    bool x11 = IsX11Session();
    bool wayland = IsWaylandSession();
    const char* desktop = g_getenv("XDG_CURRENT_DESKTOP");
    std::string note = "GTK3 window icon via gtk_window_set_icon_from_file. ";
    if (x11) {
      note += "X11 detected: window and taskbar icons update via _NET_WM_ICON.";
    } else if (wayland) {
      note += "Wayland detected";
      if (desktop) note += std::string(" (") + desktop + ")";
      note += ": GNOME/Wayland often ignores runtime window icons in favor of .desktop App-ID unless xdg-toplevel-icon-v1 is supported.";
    }
    g_autoptr(FlValue) caps = fl_value_new_map();
    fl_value_set_string_take(caps, "platform", fl_value_new_string("linux"));
    fl_value_set_string_take(caps, "launcherIcon", fl_value_new_string("unsupported"));
    fl_value_set_string_take(caps, "dockIcon", fl_value_new_string("unsupported"));
    fl_value_set_string_take(caps, "windowIcon", fl_value_new_string(x11 ? "supported" : "conditional"));
    fl_value_set_string_take(caps, "taskbarIcon", fl_value_new_string(x11 ? "supported" : "conditional"));
    fl_value_set_string_take(caps, "browserFavicon", fl_value_new_string("unsupported"));
    fl_value_set_string_take(caps, "installedPwaIcon", fl_value_new_string("unsupported"));
    fl_value_set_string_take(caps, "shortcutIcon", fl_value_new_string("conditional"));
    fl_value_set_string_take(caps, "immediateSwitch", fl_value_new_string(x11 ? "supported" : "conditional"));
    fl_value_set_string_take(caps, "deferredSwitch", fl_value_new_string("unsupported"));
    fl_value_set_string_take(caps, "requiresRestart", fl_value_new_bool(FALSE));
    fl_value_set_string_take(caps, "supportsPersistence", fl_value_new_bool(TRUE));
    fl_value_set_string_take(caps, "notes", fl_value_new_string(note.c_str()));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(caps));
  } else if (g_strcmp0(method, "initialize") == 0) {
    auto saved = ReadPersistedIcon();
    g_autoptr(FlValue) res = fl_value_new_map();
    if (saved.has_value()) {
      std::string err;
      if (ApplyGtkIcon(self->registrar, saved, &err)) {
        self->applied_in_session = TRUE;
        g_free(self->active_in_session);
        self->active_in_session = g_strdup(saved->c_str());
        fl_value_set_string_take(res, "status", fl_value_new_string("applied"));
        fl_value_set_string_take(res, "requestedIcon", fl_value_new_string(saved->c_str()));
        fl_value_set_string_take(res, "appliedIcon", fl_value_new_string(saved->c_str()));
        fl_value_set_string_take(res, "persistedIcon", fl_value_new_string(saved->c_str()));
        fl_value_set_string_take(res, "osVerified", fl_value_new_bool(IsX11Session()));
        fl_value_set_string_take(res, "message", fl_value_new_string("Restored GTK window icon."));
      } else {
        fl_value_set_string_take(res, "status", fl_value_new_string("failed"));
        fl_value_set_string_take(res, "requestedIcon", fl_value_new_string(saved->c_str()));
        fl_value_set_string_take(res, "persistedIcon", fl_value_new_string(saved->c_str()));
        fl_value_set_string_take(res, "osVerified", fl_value_new_bool(FALSE));
        fl_value_set_string_take(res, "message", fl_value_new_string(err.c_str()));
      }
    } else {
      fl_value_set_string_take(res, "status", fl_value_new_string("unchanged"));
      fl_value_set_string_take(res, "osVerified", fl_value_new_bool(FALSE));
      fl_value_set_string_take(res, "message", fl_value_new_string("Default Linux icon active."));
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(res));
  } else if (g_strcmp0(method, "getCurrentIcon") == 0) {
    auto saved = ReadPersistedIcon();
    g_autoptr(FlValue) val = saved.has_value()
                                 ? fl_value_new_string(saved->c_str())
                                 : fl_value_new_null();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (g_strcmp0(method, "setIconWithResult") == 0 ||
             g_strcmp0(method, "setIcon") == 0) {
    bool is_detailed = (g_strcmp0(method, "setIconWithResult") == 0);
    std::optional<std::string> icon_name;
    FlValue* args = fl_method_call_get_args(method_call);
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* v = fl_value_lookup_string(args, "iconName");
      if (v != nullptr && fl_value_get_type(v) == FL_VALUE_TYPE_STRING) {
        const gchar* s = fl_value_get_string(v);
        if (s != nullptr && s[0] != '\0') {
          icon_name = std::string(s);
        }
      }
    }

    auto current_saved = ReadPersistedIcon();
    std::optional<std::string> session_icon =
        self->active_in_session ? std::optional<std::string>(self->active_in_session)
                                : std::nullopt;
    if (is_detailed && self->applied_in_session && session_icon == icon_name &&
        current_saved == icon_name) {
      g_autoptr(FlValue) res = fl_value_new_map();
      fl_value_set_string_take(res, "status", fl_value_new_string("unchanged"));
      fl_value_set_string_take(
          res, "requestedIcon",
          icon_name.has_value() ? fl_value_new_string(icon_name->c_str())
                                : fl_value_new_null());
      fl_value_set_string_take(
          res, "appliedIcon",
          current_saved.has_value() ? fl_value_new_string(current_saved->c_str())
                                    : fl_value_new_null());
      fl_value_set_string_take(
          res, "persistedIcon",
          current_saved.has_value() ? fl_value_new_string(current_saved->c_str())
                                    : fl_value_new_null());
      fl_value_set_string_take(res, "osVerified", fl_value_new_bool(FALSE));
      fl_value_set_string_take(
          res, "message",
          fl_value_new_string("Requested Linux window icon is already active."));
      response = FL_METHOD_RESPONSE(fl_method_success_response_new(res));
      fl_method_call_respond(method_call, response, nullptr);
      return;
    }

    std::string err;
    if (!ApplyGtkIcon(self->registrar, icon_name, &err)) {
      if (is_detailed) {
        g_autoptr(FlValue) res = fl_value_new_map();
        fl_value_set_string_take(res, "status", fl_value_new_string("failed"));
        fl_value_set_string_take(
            res, "requestedIcon",
            icon_name.has_value() ? fl_value_new_string(icon_name->c_str())
                                  : fl_value_new_null());
        fl_value_set_string_take(
            res, "persistedIcon",
            current_saved.has_value() ? fl_value_new_string(current_saved->c_str())
                                      : fl_value_new_null());
        fl_value_set_string_take(res, "osVerified", fl_value_new_bool(FALSE));
        fl_value_set_string_take(res, "message", fl_value_new_string(err.c_str()));
        response = FL_METHOD_RESPONSE(fl_method_success_response_new(res));
      } else {
        response = FL_METHOD_RESPONSE(
            fl_method_error_response_new("SET_ICON_FAILED", err.c_str(), nullptr));
      }
    } else {
      WritePersistedIcon(icon_name);
      self->applied_in_session = TRUE;
      g_free(self->active_in_session);
      self->active_in_session =
          icon_name.has_value() ? g_strdup(icon_name->c_str()) : nullptr;
      if (is_detailed) {
        g_autoptr(FlValue) res = fl_value_new_map();
        fl_value_set_string_take(res, "status", fl_value_new_string("applied"));
        fl_value_set_string_take(
            res, "requestedIcon",
            icon_name.has_value() ? fl_value_new_string(icon_name->c_str())
                                  : fl_value_new_null());
        fl_value_set_string_take(
            res, "appliedIcon",
            icon_name.has_value() ? fl_value_new_string(icon_name->c_str())
                                  : fl_value_new_null());
        fl_value_set_string_take(
            res, "persistedIcon",
            icon_name.has_value() ? fl_value_new_string(icon_name->c_str())
                                  : fl_value_new_null());
        fl_value_set_string_take(res, "osVerified", fl_value_new_bool(IsX11Session()));
        fl_value_set_string_take(
            res, "message",
            fl_value_new_string(IsX11Session()
                                    ? "Applied GTK window icon on X11."
                                    : "Applied GTK window icon (Wayland compositor support varies)."));
        response = FL_METHOD_RESPONSE(fl_method_success_response_new(res));
      } else {
        response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
      }
    }
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(method_call, response, nullptr);
}

static void app_brand_kit_plugin_dispose(GObject* object) {
  AppBrandKitPlugin* self = APP_BRAND_KIT_PLUGIN(object);
  g_clear_pointer(&self->active_in_session, g_free);
  G_OBJECT_CLASS(app_brand_kit_plugin_parent_class)->dispose(object);
}

static void app_brand_kit_plugin_class_init(AppBrandKitPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = app_brand_kit_plugin_dispose;
}

static void app_brand_kit_plugin_init(AppBrandKitPlugin* self) {}

static void method_call_cb(FlMethodChannel* channel,
                           FlMethodCall* method_call,
                           gpointer user_data) {
  AppBrandKitPlugin* plugin = APP_BRAND_KIT_PLUGIN(user_data);
  app_brand_kit_plugin_handle_method_call(plugin, method_call);
}

void app_brand_kit_plugin_register_with_registrar(FlPluginRegistrar* registrar) {
  AppBrandKitPlugin* plugin = APP_BRAND_KIT_PLUGIN(
      g_object_new(app_brand_kit_plugin_get_type(), nullptr));
  plugin->registrar = registrar;

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  g_autoptr(FlMethodChannel) channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar), "app_brand_kit",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      channel, method_call_cb, g_object_ref(plugin), g_object_unref);

  g_object_unref(plugin);
}
