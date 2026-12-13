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

#include "points_overlay.h"

#include <objidl.h>
// GDI+ draws with smooth edges and see-through colours, which plain GDI
// cannot. It needs min/max from <algorithm> because NOMINMAX is set.
#include <algorithm>
using std::max;
using std::min;
#include <gdiplus.h>

namespace {

constexpr wchar_t kClassName[] = L"ScreenPointsOverlay";
constexpr ULONGLONG kShowForMs = 8000;
constexpr UINT_PTR kTimer = 1;

// The monitors in the order Windows lists them.
BOOL CALLBACK CollectMonitor(HMONITOR monitor, HDC, LPRECT, LPARAM data) {
  reinterpret_cast<std::vector<HMONITOR>*>(data)->push_back(monitor);
  return TRUE;
}

}  // namespace

PointsOverlay::PointsOverlay() {}

PointsOverlay::~PointsOverlay() {
  Hide();
  if (gdiplus_token_ != 0) Gdiplus::GdiplusShutdown(gdiplus_token_);
}

void PointsOverlay::Show(int screen) {
  if (window_ != nullptr) return;
  if (gdiplus_token_ == 0) {
    Gdiplus::GdiplusStartupInput input;
    Gdiplus::GdiplusStartup(&gdiplus_token_, &input, nullptr);
  }
  WNDCLASS window_class{};
  window_class.lpfnWndProc = WindowProc;
  window_class.hInstance = GetModuleHandle(nullptr);
  window_class.lpszClassName = kClassName;
  RegisterClass(&window_class);  // fails harmlessly if already registered

  std::vector<HMONITOR> monitors;
  EnumDisplayMonitors(nullptr, nullptr, CollectMonitor,
                      reinterpret_cast<LPARAM>(&monitors));
  HMONITOR monitor = (screen >= 0 && screen < static_cast<int>(monitors.size()))
                         ? monitors[screen]
                         : MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO info{sizeof(MONITORINFO)};
  GetMonitorInfo(monitor, &info);
  area_ = info.rcMonitor;

  window_ = CreateWindowEx(
      WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOPMOST | WS_EX_TOOLWINDOW |
          WS_EX_NOACTIVATE,
      kClassName, L"Screen points", WS_POPUP, area_.left, area_.top,
      area_.right - area_.left, area_.bottom - area_.top, nullptr, nullptr,
      GetModuleHandle(nullptr), this);
  SetWindowLongPtr(window_, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));
  SetTimer(window_, kTimer, 250, nullptr);
  Draw();
  ShowWindow(window_, SW_SHOWNOACTIVATE);
}

void PointsOverlay::Hide() {
  if (window_ == nullptr) return;
  KillTimer(window_, kTimer);
  DestroyWindow(window_);
  window_ = nullptr;
  points_.clear();
}

void PointsOverlay::AddPoint(double x, double y, const std::wstring& label) {
  if (window_ == nullptr) return;
  points_.push_back(Point{x, y, label, GetTickCount64() + kShowForMs});
  Draw();
}

void PointsOverlay::Expire() {
  const ULONGLONG now = GetTickCount64();
  const size_t before = points_.size();
  points_.erase(std::remove_if(points_.begin(), points_.end(),
                               [now](const Point& p) { return p.until <= now; }),
                points_.end());
  if (points_.size() != before) Draw();
}

// Draws every point into a see-through picture the size of the screen and
// hands it to Windows ("UpdateLayeredWindow"), which shows it over
// everything with its transparency.
void PointsOverlay::Draw() {
  if (window_ == nullptr) return;
  const int width = area_.right - area_.left;
  const int height = area_.bottom - area_.top;
  HDC screen_dc = GetDC(nullptr);
  const float scale = GetDeviceCaps(screen_dc, LOGPIXELSX) / 96.0f;
  HDC memory_dc = CreateCompatibleDC(screen_dc);

  BITMAPINFO bitmap_info{};
  bitmap_info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bitmap_info.bmiHeader.biWidth = width;
  bitmap_info.bmiHeader.biHeight = -height;  // negative: rows top to bottom
  bitmap_info.bmiHeader.biPlanes = 1;
  bitmap_info.bmiHeader.biBitCount = 32;
  bitmap_info.bmiHeader.biCompression = BI_RGB;
  void* bits = nullptr;
  HBITMAP bitmap = CreateDIBSection(memory_dc, &bitmap_info, DIB_RGB_COLORS,
                                    &bits, nullptr, 0);
  HGDIOBJ old_bitmap = SelectObject(memory_dc, bitmap);
  {
    // Premultiplied alpha (PARGB) is what UpdateLayeredWindow expects.
    Gdiplus::Bitmap canvas(width, height, width * 4, PixelFormat32bppPARGB,
                           static_cast<BYTE*>(bits));
    Gdiplus::Graphics graphics(&canvas);
    graphics.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    graphics.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAlias);
    graphics.Clear(Gdiplus::Color(0, 0, 0, 0));
    const float radius = 14 * scale;
    Gdiplus::SolidBrush fill(Gdiplus::Color(90, 255, 193, 7));
    Gdiplus::Pen ring(Gdiplus::Color(255, 255, 193, 7), 3 * scale);
    Gdiplus::SolidBrush backing(Gdiplus::Color(200, 0, 0, 0));
    Gdiplus::SolidBrush white(Gdiplus::Color(255, 255, 255, 255));
    Gdiplus::Font font(L"Segoe UI", 11 * scale, Gdiplus::FontStyleRegular,
                       Gdiplus::UnitPoint);
    for (const Point& point : points_) {
      const float cx = static_cast<float>(point.x * width);
      const float cy = static_cast<float>(point.y * height);
      graphics.FillEllipse(&fill, cx - radius, cy - radius, 2 * radius,
                           2 * radius);
      graphics.DrawEllipse(&ring, cx - radius, cy - radius, 2 * radius,
                           2 * radius);
      if (point.label.empty()) continue;
      Gdiplus::RectF measured;
      graphics.MeasureString(point.label.c_str(), -1, &font,
                             Gdiplus::PointF(0, 0), &measured);
      const float pad = 6 * scale;
      Gdiplus::RectF box(cx + radius + 4 * scale, cy - radius,
                         measured.Width + 2 * pad, measured.Height + 2 * pad);
      graphics.FillRectangle(&backing, box);
      graphics.DrawString(point.label.c_str(), -1, &font,
                          Gdiplus::PointF(box.X + pad, box.Y + pad), &white);
    }
  }
  POINT origin{area_.left, area_.top};
  SIZE size{width, height};
  POINT source{0, 0};
  BLENDFUNCTION blend{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
  UpdateLayeredWindow(window_, screen_dc, &origin, &size, memory_dc, &source,
                      0, &blend, ULW_ALPHA);
  SelectObject(memory_dc, old_bitmap);
  DeleteObject(bitmap);
  DeleteDC(memory_dc);
  ReleaseDC(nullptr, screen_dc);
}

LRESULT CALLBACK PointsOverlay::WindowProc(HWND window, UINT message,
                                           WPARAM wparam, LPARAM lparam) {
  if (message == WM_TIMER) {
    auto* self = reinterpret_cast<PointsOverlay*>(
        GetWindowLongPtr(window, GWLP_USERDATA));
    if (self != nullptr) self->Expire();
    return 0;
  }
  return DefWindowProc(window, message, wparam, lparam);
}
