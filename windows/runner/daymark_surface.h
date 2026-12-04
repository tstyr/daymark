#ifndef RUNNER_DAYMARK_SURFACE_H_
#define RUNNER_DAYMARK_SURFACE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>
#include <string>

class DaymarkSurface {
 public:
  DaymarkSurface(HWND main, flutter::BinaryMessenger* messenger);
  ~DaymarkSurface();
  std::optional<LRESULT> Handle(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  static LRESULT CALLBACK MiniProc(HWND window, UINT message, WPARAM wparam,
                                  LPARAM lparam);
  void ShowMini();
  void Update(const flutter::EncodableMap& state);
  void Clear();
  void Tray(bool add);
  void Notify();
  void Send(const std::string& action);
  void Paint();
  void Layout();
  void RestoreMain();
  void SaveMain();
  void SaveMini();
  const wchar_t* Label(const wchar_t* ja, const wchar_t* en) const;
  int Seconds() const;

  HWND main_;
  HWND mini_ = nullptr;
  HWND pause_ = nullptr;
  HWND end_ = nullptr;
  HWND opacity_ = nullptr;
  HWND pinned_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::wstring title_;
  std::string phase_;
  bool active_ = false, running_ = false, countdown_ = false, notify_ = false;
  bool sound_ = true, japanese_ = false, dark_ = false, tray_ = false;
  bool topmost_ = true, reduced_opacity_ = false, closing_ = false;
  int seconds_ = 0;
  ULONGLONG anchor_ = 0;
  UINT taskbar_created_ = 0;
};

#endif
