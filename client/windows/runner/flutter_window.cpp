#include "flutter_window.h"

#include <optional>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  clipboard_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "io.clipbridge/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  clipboard_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() == "start") {
      if (!clipboard_watching_ && !AddClipboardFormatListener(GetHandle())) {
        result->Error("clipboard_listener_failed", "Windows rejected the clipboard listener");
        return;
      }
      clipboard_watching_ = true;
      result->Success();
    } else if (call.method_name() == "stop") {
      if (clipboard_watching_) RemoveClipboardFormatListener(GetHandle());
      clipboard_watching_ = false;
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (clipboard_watching_) RemoveClipboardFormatListener(GetHandle());
  clipboard_watching_ = false;
  clipboard_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_CLIPBOARDUPDATE:
      if (clipboard_watching_) ReadClipboard(hwnd);
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::ReadClipboard(HWND hwnd) {
  if (!clipboard_channel_ || !OpenClipboard(hwnd)) return;
  const UINT excluded = RegisterClipboardFormatW(L"ExcludeClipboardContentFromMonitorProcessing");
  if (excluded != 0 && IsClipboardFormatAvailable(excluded)) {
    CloseClipboard();
    return;
  }
  auto value = std::make_unique<flutter::EncodableValue>();
  HANDLE handle = GetClipboardData(CF_UNICODETEXT);
  if (handle != nullptr) {
    const SIZE_T size = GlobalSize(handle);
    // A text of <=64 KiB UTF-8 cannot require more than this UTF-16 allocation.
    if (size > 0 && size <= 131074) {
      const wchar_t* text = static_cast<const wchar_t*>(GlobalLock(handle));
      if (text != nullptr) {
        const size_t capacity = size / sizeof(wchar_t);
        size_t length = 0;
        while (length < capacity && text[length] != L'\0') ++length;
        if (length < capacity) {
          const int n = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, text,
              static_cast<int>(length), nullptr, 0, nullptr, nullptr);
          if (n > 0 && n <= 65536) {
            std::string utf8(static_cast<size_t>(n), '\0');
            WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, text,
                static_cast<int>(length), utf8.data(), n, nullptr, nullptr);
            value = std::make_unique<flutter::EncodableValue>(utf8);
          }
        }
        GlobalUnlock(handle);
      }
    }
  }
  CloseClipboard();
  clipboard_channel_->InvokeMethod("clipboardChanged", std::move(value));
}
