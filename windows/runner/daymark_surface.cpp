#include "daymark_surface.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <algorithm>
#include <cstdio>
#include <variant>

#include "resource.h"

namespace {
constexpr UINT kTray = WM_APP + 32;
constexpr UINT kTick = 17;
constexpr UINT kTrayId = 7;
constexpr int kPause = 4101, kEnd = 4102, kPin = 4103, kOpacity = 4104;
constexpr wchar_t kMiniClass[] = L"DaymarkFocusSurface";
constexpr wchar_t kRegistry[] = L"Software\\Daymark\\Window";

template <typename T>
T Field(const flutter::EncodableMap& map, const char* name, T fallback) {
  const auto found = map.find(flutter::EncodableValue(name));
  if (found == map.end()) return fallback;
  const auto* value = std::get_if<T>(&found->second);
  return value ? *value : fallback;
}

std::wstring Wide(const std::string& input) {
  const int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, input.data(),
                                        static_cast<int>(input.size()), nullptr, 0);
  if (length <= 0) return {};
  std::wstring result(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, input.data(),
                      static_cast<int>(input.size()), result.data(), length);
  return result;
}

NOTIFYICONDATAW TrayData(HWND window) {
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = window;
  data.uID = kTrayId;
  return data;
}

bool LoadRect(const wchar_t* name, RECT* rect) {
  DWORD length = sizeof(*rect);
  return RegGetValueW(HKEY_CURRENT_USER, kRegistry, name, RRF_RT_REG_BINARY,
                      nullptr, rect, &length) == ERROR_SUCCESS &&
         length == sizeof(*rect) && rect->right > rect->left &&
         rect->bottom > rect->top &&
         MonitorFromRect(rect, MONITOR_DEFAULTTONULL) != nullptr;
}

void StoreRect(const wchar_t* name, const RECT& rect) {
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kRegistry, 0, nullptr, 0,
                      KEY_SET_VALUE, nullptr, &key, nullptr) == ERROR_SUCCESS) {
    RegSetValueExW(key, name, 0, REG_BINARY,
                   reinterpret_cast<const BYTE*>(&rect), sizeof(rect));
    RegCloseKey(key);
  }
}
}  // namespace

DaymarkSurface::DaymarkSurface(HWND main, flutter::BinaryMessenger* messenger)
    : main_(main) {
  taskbar_created_ = RegisterWindowMessageW(L"TaskbarCreated");
  RestoreMain();
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "dev.daymark.app/platform", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "showMini") {
      const auto* title = call.arguments() ? std::get_if<std::string>(call.arguments()) : nullptr;
      if (title != nullptr && title_.empty()) title_ = Wide(*title);
      ShowMini();
      result->Success();
    } else if (call.method_name() == "updateSurface") {
      const auto* state = call.arguments() ? std::get_if<flutter::EncodableMap>(call.arguments()) : nullptr;
      if (state) Update(*state);
      result->Success();
    } else if (call.method_name() == "clearSurface") {
      Clear();
      result->Success();
    } else if (call.method_name() == "consumeAction") {
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}

DaymarkSurface::~DaymarkSurface() {
  channel_->SetMethodCallHandler(nullptr);
  if (mini_) DestroyWindow(mini_);
  Tray(false);
}

const wchar_t* DaymarkSurface::Label(const wchar_t* ja, const wchar_t* en) const {
  return japanese_ ? ja : en;
}

void DaymarkSurface::RestoreMain() {
  RECT rect{};
  if (LoadRect(L"main", &rect)) {
    SetWindowPos(main_, nullptr, rect.left, rect.top, rect.right - rect.left,
                 rect.bottom - rect.top, SWP_NOACTIVATE | SWP_NOZORDER);
  }
}

void DaymarkSurface::SaveMain() {
  WINDOWPLACEMENT placement{sizeof(placement)};
  if (GetWindowPlacement(main_, &placement)) StoreRect(L"main", placement.rcNormalPosition);
}

void DaymarkSurface::SaveMini() {
  RECT rect{};
  if (mini_ && GetWindowRect(mini_, &rect)) StoreRect(L"mini", rect);
}

void DaymarkSurface::Tray(bool add) {
  if (add == tray_) return;
  auto data = TrayData(main_);
  if (add) {
    data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    data.uCallbackMessage = kTray;
    data.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
    wcscpy_s(data.szTip, L"Daymark");
    tray_ = Shell_NotifyIconW(NIM_ADD, &data) == TRUE;
  } else {
    Shell_NotifyIconW(NIM_DELETE, &data);
    tray_ = false;
  }
}

void DaymarkSurface::Notify() {
  if (!notify_) return;
  Tray(true);
  auto data = TrayData(main_);
  data.uFlags = NIF_INFO;
  data.dwInfoFlags = NIIF_INFO | (sound_ ? 0 : NIIF_NOSOUND);
  wcscpy_s(data.szInfoTitle, L"Daymark");
  wcscpy_s(data.szInfo, Label(L"タイマーが終了しました", L"Timer finished"));
  Shell_NotifyIconW(NIM_MODIFY, &data);
}

std::optional<LRESULT> DaymarkSurface::Handle(UINT message, WPARAM wparam, LPARAM lparam) {
  if (taskbar_created_ && message == taskbar_created_ && tray_) {
    tray_ = false;
    Tray(true);
    return 0;
  }
  switch (message) {
    case WM_CLOSE:
      SaveMain();
      if (active_ && tray_ && !closing_) {
        ShowWindow(main_, SW_HIDE);
        return 0;
      }
      break;
    case WM_GETMINMAXINFO: {
      auto* dimensions = reinterpret_cast<MINMAXINFO*>(lparam);
      const UINT dpi = GetDpiForWindow(main_);
      dimensions->ptMinTrackSize = {MulDiv(390, dpi, 96), MulDiv(460, dpi, 96)};
      return 0;
    }
    case kTray:
      if (lparam == WM_LBUTTONUP) {
        ShowWindow(main_, SW_RESTORE);
        SetForegroundWindow(main_);
      } else if (lparam == WM_RBUTTONUP) {
        POINT cursor{};
        GetCursorPos(&cursor);
        HMENU menu = CreatePopupMenu();
        AppendMenuW(menu, MF_STRING, 1, Label(L"メイン画面", L"Open Daymark"));
        AppendMenuW(menu, MF_STRING, 2, Label(L"ミニタイマー", L"Mini timer"));
        AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
        AppendMenuW(menu, MF_STRING, 3, Label(L"終了", L"Quit"));
        SetForegroundWindow(main_);
        const UINT chosen = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY, cursor.x, cursor.y, 0, main_, nullptr);
        DestroyMenu(menu);
        if (chosen == 1) {
          ShowWindow(main_, SW_RESTORE);
        } else if (chosen == 2) {
          ShowMini();
        } else if (chosen == 3) {
          closing_ = true;
          PostMessageW(main_, WM_CLOSE, 0, 0);
        }
      }
      return 0;
  }
  return std::nullopt;
}

void DaymarkSurface::Send(const std::string& action) {
  if (!active_) return;
  channel_->InvokeMethod("action", std::make_unique<flutter::EncodableValue>(action));
}

int DaymarkSurface::Seconds() const {
  const auto passed = running_ ? static_cast<int>((GetTickCount64() - anchor_) / 1000) : 0;
  return countdown_ ? std::max(0, seconds_ - passed) : seconds_ + passed;
}

void DaymarkSurface::Update(const flutter::EncodableMap& state) {
  const auto new_phase = Field(state, "phase", std::string{});
  const bool new_active = Field(state, "active", false);
  const bool completed = active_ && running_ && countdown_ && Seconds() <= 1 &&
      (!new_active || new_phase != phase_);
  title_ = Wide(Field(state, "title", std::string{}));
  phase_ = new_phase;
  japanese_ = Field(state, "japanese", false);
  dark_ = Field(state, "dark", false);
  notify_ = Field(state, "notify", false);
  sound_ = Field(state, "sound", true);
  active_ = new_active;
  running_ = Field(state, "running", false);
  countdown_ = Field(state, "countdown", false);
  seconds_ = Field<int32_t>(state, "seconds", 0);
  anchor_ = GetTickCount64();
  if (active_) Tray(true);
  if (completed) Notify();
  if (mini_) {
    Layout();
    InvalidateRect(mini_, nullptr, TRUE);
  }
}

void DaymarkSurface::Clear() {
  active_ = false;
  running_ = false;
  seconds_ = 0;
  title_.clear();
  phase_.clear();
  notify_ = false;
  if (mini_) DestroyWindow(mini_);
  Tray(false);
}

void DaymarkSurface::ShowMini() {
  if (!mini_) {
    WNDCLASSEXW window_class{};
    window_class.cbSize = sizeof(window_class);
    window_class.lpfnWndProc = MiniProc;
    window_class.hInstance = GetModuleHandleW(nullptr);
    window_class.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    window_class.lpszClassName = kMiniClass;
    RegisterClassExW(&window_class);
    RECT placement{};
    if (!LoadRect(L"mini", &placement)) placement = {140, 140, 490, 344};
    mini_ = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_LAYERED,
        kMiniClass, Label(L"ミニタイマー", L"Mini timer"),
        WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_THICKFRAME,
        placement.left, placement.top, placement.right - placement.left,
        placement.bottom - placement.top, nullptr, nullptr, GetModuleHandleW(nullptr), this);
    if (!mini_) return;
    auto button = [this](int id) {
      return CreateWindowW(L"BUTTON", L"", WS_CHILD | WS_VISIBLE | WS_TABSTOP | BS_PUSHBUTTON,
          0, 0, 0, 0, mini_, reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),
          GetModuleHandleW(nullptr), nullptr);
    };
    pause_ = button(kPause);
    end_ = button(kEnd);
    pinned_ = button(kPin);
    opacity_ = button(kOpacity);
    SetLayeredWindowAttributes(mini_, 0, static_cast<BYTE>(reduced_opacity_ ? 216 : 255), LWA_ALPHA);
    SetTimer(mini_, kTick, 250, nullptr);
    Layout();
  }
  ShowWindow(mini_, SW_SHOWNORMAL);
  SetForegroundWindow(mini_);
}

void DaymarkSurface::Layout() {
  if (!mini_ || !pause_) return;
  RECT view{};
  GetClientRect(mini_, &view);
  const int width = view.right;
  const int y = std::max(100L, view.bottom - 43);
  const int gap = 5;
  const int size = std::max(44, (width - 24 - 3 * gap) / 4);
  const HWND buttons[] = {pause_, end_, pinned_, opacity_};
  for (int i = 0; i < 4; ++i) MoveWindow(buttons[i], 12 + i * (size + gap), y, size, 30, TRUE);
  SetWindowTextW(pause_, running_ ? Label(L"一時停止", L"Pause") : Label(L"再開", L"Resume"));
  SetWindowTextW(end_, Label(L"終了", L"End"));
  SetWindowTextW(pinned_, topmost_ ? Label(L"固定解除", L"Unpin") : Label(L"固定", L"Pin"));
  SetWindowTextW(opacity_, reduced_opacity_ ? L"100%" : L"85%");
  EnableWindow(pause_, active_);
  EnableWindow(end_, active_);
}

void DaymarkSurface::Paint() {
  PAINTSTRUCT drawing{};
  HDC dc = BeginPaint(mini_, &drawing);
  RECT view{};
  GetClientRect(mini_, &view);
  HBRUSH background = CreateSolidBrush(dark_ ? RGB(35, 37, 41) : RGB(249, 250, 252));
  FillRect(dc, &view, background);
  DeleteObject(background);
  SetBkMode(dc, TRANSPARENT);
  SetTextColor(dc, dark_ ? RGB(242, 243, 246) : RGB(23, 25, 30));
  const int dpi = GetDpiForWindow(mini_);
  auto draw = [dc, dpi, &view](const wchar_t* value, int y, int height, int size, int weight, const wchar_t* family) {
    HFONT font = CreateFontW(-MulDiv(size, dpi, 96), 0, 0, 0, weight, FALSE, FALSE, FALSE,
        DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, CLEARTYPE_QUALITY, DEFAULT_PITCH, family);
    const HGDIOBJ previous = SelectObject(dc, font);
    RECT row{12, y, view.right - 12, y + height};
    DrawTextW(dc, value, -1, &row, DT_CENTER | DT_SINGLELINE | DT_END_ELLIPSIS | DT_NOPREFIX);
    SelectObject(dc, previous);
    DeleteObject(font);
  };
  const auto phase = phase_ == "shortBreak" ? Label(L"短い休憩", L"Short break") :
      phase_ == "longBreak" ? Label(L"長い休憩", L"Long break") : Label(L"集中", L"Focus");
  draw(title_.empty() ? phase : title_.c_str(), 10, 26, 15, FW_SEMIBOLD, L"Segoe UI");
  const int seconds = Seconds();
  wchar_t text[24]{};
  swprintf_s(text, L"%02d:%02d", seconds / 60, seconds % 60);
  draw(text, 35, 55, 43, FW_SEMIBOLD, L"Consolas");
  if (!title_.empty()) draw(phase, 90, 20, 12, FW_NORMAL, L"Segoe UI");
  EndPaint(mini_, &drawing);
}

LRESULT CALLBACK DaymarkSurface::MiniProc(HWND window, UINT message, WPARAM wp, LPARAM lp) {
  if (message == WM_NCCREATE) {
    const auto* data = reinterpret_cast<CREATESTRUCTW*>(lp);
    auto* self = static_cast<DaymarkSurface*>(data->lpCreateParams);
    self->mini_ = window;
    SetWindowLongPtrW(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
  }
  auto* self = reinterpret_cast<DaymarkSurface*>(GetWindowLongPtrW(window, GWLP_USERDATA));
  if (!self) return DefWindowProcW(window, message, wp, lp);
  switch (message) {
    case WM_PAINT: self->Paint(); return 0;
    case WM_ERASEBKGND: return 1;
    case WM_TIMER: InvalidateRect(window, nullptr, FALSE); return 0;
    case WM_SIZE: self->Layout(); return 0;
    case WM_EXITSIZEMOVE: self->SaveMini(); break;
    case WM_CLOSE: self->SaveMini(); DestroyWindow(window); return 0;
    case WM_DESTROY:
      KillTimer(window, kTick);
      self->mini_ = nullptr;
      self->pause_ = nullptr;
      return 0;
    case WM_GETMINMAXINFO: {
      auto* minmax = reinterpret_cast<MINMAXINFO*>(lp);
      minmax->ptMinTrackSize = {280, 185};
      return 0;
    }
    case WM_COMMAND:
      switch (LOWORD(wp)) {
        case kPause: self->Send(self->running_ ? "pause" : "resume"); return 0;
        case kEnd: self->Send("end"); return 0;
        case kPin:
          self->topmost_ = !self->topmost_;
          SetWindowPos(window, self->topmost_ ? HWND_TOPMOST : HWND_NOTOPMOST,
              0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
          self->Layout();
          return 0;
        case kOpacity:
          self->reduced_opacity_ = !self->reduced_opacity_;
          SetLayeredWindowAttributes(window, 0, static_cast<BYTE>(self->reduced_opacity_ ? 216 : 255), LWA_ALPHA);
          self->Layout();
          return 0;
      }
      break;
  }
  return DefWindowProcW(window, message, wp, lp);
}
