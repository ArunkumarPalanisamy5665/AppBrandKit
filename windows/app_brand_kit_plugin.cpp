#include "include/app_brand_kit/app_brand_kit_plugin_c_api.h"

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>

#include <windows.h>

#include <filesystem>
#include <fstream>
#include <memory>
#include <optional>
#include <string>

namespace {

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int len = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(len - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, out.data(), len);
  return out;
}

std::filesystem::path GetExecutableDir() {
  wchar_t buf[MAX_PATH];
  DWORD len = GetModuleFileNameW(nullptr, buf, MAX_PATH);
  if (len == 0) return std::filesystem::current_path();
  return std::filesystem::path(std::wstring(buf, len)).parent_path();
}

std::filesystem::path GetStateFilePath() {
  wchar_t* appdata = nullptr;
  size_t len = 0;
  std::filesystem::path base;
  if (_wdupenv_s(&appdata, &len, L"LOCALAPPDATA") == 0 && appdata != nullptr) {
    base = std::filesystem::path(appdata);
    free(appdata);
  } else {
    base = GetExecutableDir();
  }
  wchar_t exe_buf[MAX_PATH];
  DWORD exe_len = GetModuleFileNameW(nullptr, exe_buf, MAX_PATH);
  std::wstring exe_stem = exe_len > 0
      ? std::filesystem::path(std::wstring(exe_buf, exe_len)).stem().wstring()
      : L"app";
  std::filesystem::path dir = base / L"app_brand_kit";
  std::error_code ec;
  std::filesystem::create_directories(dir, ec);
  return dir / (exe_stem + L".txt");
}

bool IsValidIconName(const std::string& name) {
  return !name.empty() && name.find('/') == std::string::npos &&
         name.find('\\') == std::string::npos &&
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

class AppBrandKitPlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows* registrar);

  explicit AppBrandKitPlugin(flutter::PluginRegistrarWindows* registrar);
  virtual ~AppBrandKitPlugin();

  AppBrandKitPlugin(const AppBrandKitPlugin&) = delete;
  AppBrandKitPlugin& operator=(const AppBrandKitPlugin&) = delete;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void DestroyOwnedIcons();
  bool ApplyIcon(const std::optional<std::string>& icon_name, std::string* err);

  flutter::PluginRegistrarWindows* registrar_;
  HICON small_icon_ = nullptr;
  HICON big_icon_ = nullptr;
  bool applied_in_session_ = false;
  std::optional<std::string> active_in_session_;
};

void AppBrandKitPlugin::RegisterWithRegistrar(
    flutter::PluginRegistrarWindows* registrar) {
  auto channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          registrar->messenger(), "app_brand_kit",
          &flutter::StandardMethodCodec::GetInstance());

  auto plugin = std::make_unique<AppBrandKitPlugin>(registrar);
  channel->SetMethodCallHandler(
      [plugin_pointer = plugin.get()](const auto& call, auto result) {
        plugin_pointer->HandleMethodCall(call, std::move(result));
      });

  registrar->AddPlugin(std::move(plugin));
}

AppBrandKitPlugin::AppBrandKitPlugin(flutter::PluginRegistrarWindows* registrar)
    : registrar_(registrar) {}

AppBrandKitPlugin::~AppBrandKitPlugin() {
  DestroyOwnedIcons();
}

void AppBrandKitPlugin::DestroyOwnedIcons() {
  if (small_icon_ != nullptr) {
    DestroyIcon(small_icon_);
    small_icon_ = nullptr;
  }
  if (big_icon_ != nullptr) {
    DestroyIcon(big_icon_);
    big_icon_ = nullptr;
  }
}

bool AppBrandKitPlugin::ApplyIcon(const std::optional<std::string>& icon_name,
                                  std::string* err) {
  HWND hwnd = nullptr;
  if (registrar_->GetView() != nullptr) {
    hwnd = GetAncestor(registrar_->GetView()->GetNativeWindow(), GA_ROOT);
  }
  if (hwnd == nullptr) {
    if (err) *err = "Active Windows HWND not available.";
    return false;
  }

  if (icon_name.has_value() && !IsValidIconName(*icon_name)) {
    if (err) *err = "Invalid Windows icon name: " + *icon_name;
    return false;
  }

  std::filesystem::path data_dir = GetExecutableDir() / "data" / "app_brand_kit";
  std::string filename =
      (icon_name.has_value() && !icon_name->empty()) ? (*icon_name + ".ico")
                                                     : "default.ico";
  std::filesystem::path ico_path = data_dir / filename;

  if (!std::filesystem::exists(ico_path)) {
    if (!icon_name.has_value() || icon_name->empty()) {
      // Fallback to embedded executable icon resource if default.ico wasn't bundled.
      DestroyOwnedIcons();
      HICON embedded_small = static_cast<HICON>(LoadImageW(
          GetModuleHandleW(nullptr), MAKEINTRESOURCEW(101), IMAGE_ICON,
          GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), 0));
      HICON embedded_big = static_cast<HICON>(LoadImageW(
          GetModuleHandleW(nullptr), MAKEINTRESOURCEW(101), IMAGE_ICON,
          GetSystemMetrics(SM_CXICON), GetSystemMetrics(SM_CYICON), 0));
      if (embedded_small != nullptr || embedded_big != nullptr) {
        small_icon_ = embedded_small;
        big_icon_ = embedded_big;
        SendMessageW(hwnd, WM_SETICON, ICON_SMALL,
                     reinterpret_cast<LPARAM>(small_icon_));
        SendMessageW(hwnd, WM_SETICON, ICON_BIG,
                     reinterpret_cast<LPARAM>(big_icon_));
        return true;
      }
    }
    if (err) {
      *err = "Windows ICO asset not found at: " + ico_path.string() +
             ". Run `dart run app_brand_kit` to bundle alternate .ico files.";
    }
    return false;
  }

  std::wstring wpath = ico_path.wstring();
  HICON new_small = static_cast<HICON>(
      LoadImageW(nullptr, wpath.c_str(), IMAGE_ICON,
                 GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON),
                 LR_LOADFROMFILE));
  HICON new_big = static_cast<HICON>(
      LoadImageW(nullptr, wpath.c_str(), IMAGE_ICON,
                 GetSystemMetrics(SM_CXICON), GetSystemMetrics(SM_CYICON),
                 LR_LOADFROMFILE));

  if (new_small == nullptr && new_big == nullptr) {
    if (err) *err = "LoadImageW failed to load ICO file: " + ico_path.string();
    return false;
  }

  SendMessageW(hwnd, WM_SETICON, ICON_SMALL, reinterpret_cast<LPARAM>(new_small));
  SendMessageW(hwnd, WM_SETICON, ICON_BIG, reinterpret_cast<LPARAM>(new_big));
  DestroyOwnedIcons();
  small_icon_ = new_small;
  big_icon_ = new_big;
  return true;
}

void AppBrandKitPlugin::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = method_call.method_name();

  if (method == "isSupported") {
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (method == "getCapabilities") {
    flutter::EncodableMap caps;
    caps[flutter::EncodableValue("platform")] = flutter::EncodableValue("windows");
    caps[flutter::EncodableValue("launcherIcon")] = flutter::EncodableValue("unsupported");
    caps[flutter::EncodableValue("dockIcon")] = flutter::EncodableValue("unsupported");
    caps[flutter::EncodableValue("windowIcon")] = flutter::EncodableValue("supported");
    caps[flutter::EncodableValue("taskbarIcon")] = flutter::EncodableValue("conditional");
    caps[flutter::EncodableValue("browserFavicon")] = flutter::EncodableValue("unsupported");
    caps[flutter::EncodableValue("installedPwaIcon")] = flutter::EncodableValue("unsupported");
    caps[flutter::EncodableValue("shortcutIcon")] = flutter::EncodableValue("conditional");
    caps[flutter::EncodableValue("immediateSwitch")] = flutter::EncodableValue("supported");
    caps[flutter::EncodableValue("deferredSwitch")] = flutter::EncodableValue("unsupported");
    caps[flutter::EncodableValue("requiresRestart")] = flutter::EncodableValue(false);
    caps[flutter::EncodableValue("supportsPersistence")] = flutter::EncodableValue(true);
    caps[flutter::EncodableValue("notes")] = flutter::EncodableValue(
        "Updates Win32 window titlebar, Alt+Tab, and unpinned taskbar icon via WM_SETICON. Pinned taskbar shortcuts may cache the executable icon on Windows 10/11.");
    result->Success(flutter::EncodableValue(caps));
    return;
  }

  if (method == "initialize") {
    auto saved = ReadPersistedIcon();
    flutter::EncodableMap res;
    if (saved.has_value()) {
      std::string err;
      if (ApplyIcon(saved, &err)) {
        applied_in_session_ = true;
        active_in_session_ = saved;
        res[flutter::EncodableValue("status")] = flutter::EncodableValue("applied");
        res[flutter::EncodableValue("requestedIcon")] = flutter::EncodableValue(*saved);
        res[flutter::EncodableValue("appliedIcon")] = flutter::EncodableValue(*saved);
        res[flutter::EncodableValue("persistedIcon")] = flutter::EncodableValue(*saved);
        res[flutter::EncodableValue("osVerified")] = flutter::EncodableValue(false);
        res[flutter::EncodableValue("message")] = flutter::EncodableValue("Restored Windows window icon.");
      } else {
        res[flutter::EncodableValue("status")] = flutter::EncodableValue("failed");
        res[flutter::EncodableValue("requestedIcon")] = flutter::EncodableValue(*saved);
        res[flutter::EncodableValue("persistedIcon")] = flutter::EncodableValue(*saved);
        res[flutter::EncodableValue("osVerified")] = flutter::EncodableValue(false);
        res[flutter::EncodableValue("message")] = flutter::EncodableValue(err);
      }
    } else {
      res[flutter::EncodableValue("status")] = flutter::EncodableValue("unchanged");
      res[flutter::EncodableValue("osVerified")] = flutter::EncodableValue(false);
      res[flutter::EncodableValue("message")] = flutter::EncodableValue("Default Windows icon active.");
    }
    result->Success(flutter::EncodableValue(res));
    return;
  }

  if (method == "getCurrentIcon") {
    auto saved = ReadPersistedIcon();
    if (saved.has_value()) {
      result->Success(flutter::EncodableValue(*saved));
    } else {
      result->Success(flutter::EncodableValue());
    }
    return;
  }

  if (method == "setIconWithResult" || method == "setIcon") {
    bool is_detailed = (method == "setIconWithResult");
    std::optional<std::string> icon_name;
    if (const auto* args = std::get_if<flutter::EncodableMap>(method_call.arguments())) {
      auto it = args->find(flutter::EncodableValue("iconName"));
      if (it != args->end()) {
        if (const auto* s = std::get_if<std::string>(&it->second)) {
          if (!s->empty()) icon_name = *s;
        }
      }
    }

    auto current_saved = ReadPersistedIcon();
    if (is_detailed && applied_in_session_ && active_in_session_ == icon_name &&
        current_saved == icon_name) {
      flutter::EncodableMap res;
      res[flutter::EncodableValue("status")] = flutter::EncodableValue("unchanged");
      res[flutter::EncodableValue("requestedIcon")] =
          icon_name.has_value() ? flutter::EncodableValue(*icon_name)
                                : flutter::EncodableValue();
      res[flutter::EncodableValue("appliedIcon")] =
          current_saved.has_value() ? flutter::EncodableValue(*current_saved)
                                    : flutter::EncodableValue();
      res[flutter::EncodableValue("persistedIcon")] =
          current_saved.has_value() ? flutter::EncodableValue(*current_saved)
                                    : flutter::EncodableValue();
      res[flutter::EncodableValue("osVerified")] = flutter::EncodableValue(false);
      res[flutter::EncodableValue("message")] = flutter::EncodableValue(
          "Requested Windows window icon is already active.");
      result->Success(flutter::EncodableValue(res));
      return;
    }

    std::string err;
    if (!ApplyIcon(icon_name, &err)) {
      if (is_detailed) {
        flutter::EncodableMap res;
        res[flutter::EncodableValue("status")] = flutter::EncodableValue("failed");
        res[flutter::EncodableValue("requestedIcon")] =
            icon_name.has_value() ? flutter::EncodableValue(*icon_name)
                                  : flutter::EncodableValue();
        res[flutter::EncodableValue("persistedIcon")] =
            current_saved.has_value() ? flutter::EncodableValue(*current_saved)
                                      : flutter::EncodableValue();
        res[flutter::EncodableValue("osVerified")] = flutter::EncodableValue(false);
        res[flutter::EncodableValue("message")] = flutter::EncodableValue(err);
        result->Success(flutter::EncodableValue(res));
      } else {
        result->Error("SET_ICON_FAILED", err);
      }
      return;
    }

    WritePersistedIcon(icon_name);
    applied_in_session_ = true;
    active_in_session_ = icon_name;
    if (is_detailed) {
      flutter::EncodableMap res;
      res[flutter::EncodableValue("status")] = flutter::EncodableValue("applied");
      res[flutter::EncodableValue("requestedIcon")] =
          icon_name.has_value() ? flutter::EncodableValue(*icon_name)
                                : flutter::EncodableValue();
      res[flutter::EncodableValue("appliedIcon")] =
          icon_name.has_value() ? flutter::EncodableValue(*icon_name)
                                : flutter::EncodableValue();
      res[flutter::EncodableValue("persistedIcon")] =
          icon_name.has_value() ? flutter::EncodableValue(*icon_name)
                                : flutter::EncodableValue();
      res[flutter::EncodableValue("osVerified")] = flutter::EncodableValue(false);
      res[flutter::EncodableValue("message")] = flutter::EncodableValue(
          "Updated Win32 window icon via WM_SETICON.");
      result->Success(flutter::EncodableValue(res));
    } else {
      result->Success();
    }
    return;
  }

  result->NotImplemented();
}

}  // namespace

void AppBrandKitPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  AppBrandKitPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
