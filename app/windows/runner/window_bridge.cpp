/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)

    This program is free software: you can redistribute it and/or modify it
    under the terms of the GNU Affero General Public License as published by
    the Free Software Foundation, either version 3 of the License, or (at
    your option) any later version.

    This program is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU Affero
    General Public License for more details.

    You should have received a copy of the GNU Affero General Public License
    along with this program. If not, see https://www.gnu.org/licenses/.

    SPDX-License-Identifier: AGPL-3.0-or-later

    GitHub Repository/Branch with latest version, documentation, etc:
    https://github.com/Coffilhg/Screen
    Stars are appreciated!
*/

#include "window_bridge.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <string>

namespace {

// Reads a number from the call's arguments map, whichever kind it came as.
double NumberArgument(const flutter::EncodableMap& map, const char* key,
                      double fallback) {
  auto found = map.find(flutter::EncodableValue(key));
  if (found == map.end()) return fallback;
  if (auto value = std::get_if<double>(&found->second)) return *value;
  if (auto value = std::get_if<int32_t>(&found->second)) return *value;
  if (auto value = std::get_if<int64_t>(&found->second)) {
    return static_cast<double>(*value);
  }
  return fallback;
}

std::wstring Widen(const std::string& text) {
  if (text.empty()) return std::wstring();
  int length = MultiByteToWideChar(CP_UTF8, 0, text.data(),
                                   static_cast<int>(text.size()), nullptr, 0);
  std::wstring wide(length, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                      wide.data(), length);
  return wide;
}

}  // namespace

WindowBridge::WindowBridge(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "screen/window",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    Handle(call, std::move(result));
  });
}

void WindowBridge::Handle(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const auto* arguments = std::get_if<flutter::EncodableMap>(call.arguments());
  const flutter::EncodableMap empty;
  const flutter::EncodableMap& map = arguments ? *arguments : empty;
  const std::string& method = call.method_name();
  if (method == "enterPip") {
    EnterPip(NumberArgument(map, "aspect", 16.0 / 9.0));
    result->Success(flutter::EncodableValue(true));
  } else if (method == "exitPip") {
    ExitPip();
    result->Success();
  } else if (method == "overlayShow") {
    overlay_.Show(static_cast<int>(NumberArgument(map, "screen", 0)));
    result->Success(flutter::EncodableValue(true));
  } else if (method == "overlayHide") {
    overlay_.Hide();
    result->Success();
  } else if (method == "overlayPoint") {
    std::string label;
    auto found = map.find(flutter::EncodableValue("label"));
    if (found != map.end()) {
      if (auto text = std::get_if<std::string>(&found->second)) label = *text;
    }
    overlay_.AddPoint(NumberArgument(map, "x", 0), NumberArgument(map, "y", 0),
                      Widen(label));
    result->Success();
  } else {
    result->NotImplemented();
  }
}

// Shrinks the window into the bottom right corner of its screen, keeps it
// above other windows, and remembers where it was. Its title bar stays, so
// it can still be moved, resized and closed as usual.
void WindowBridge::EnterPip(double aspect) {
  if (!pip_) {
    saved_.length = sizeof(WINDOWPLACEMENT);
    GetWindowPlacement(window_, &saved_);
    pip_ = true;
  }
  ShowWindow(window_, SW_RESTORE);
  MONITORINFO info{sizeof(MONITORINFO)};
  GetMonitorInfo(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST), &info);
  const RECT work = info.rcWork;
  const double scale = GetDpiForWindow(window_) / 96.0;
  aspect = std::clamp(aspect, 1 / 2.39, 2.39);
  // The longer side is 420 logical pixels; the title bar comes on top.
  int width = static_cast<int>((aspect >= 1 ? 420 : 420 * aspect) * scale);
  int height = static_cast<int>((aspect >= 1 ? 420 / aspect : 420) * scale) +
               static_cast<int>(32 * scale);
  const int margin = static_cast<int>(16 * scale);
  SetWindowPos(window_, HWND_TOPMOST, work.right - width - margin,
               work.bottom - height - margin, width, height, SWP_SHOWWINDOW);
}

void WindowBridge::ExitPip() {
  if (!pip_) return;
  pip_ = false;
  SetWindowPos(window_, HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
  SetWindowPlacement(window_, &saved_);
}
