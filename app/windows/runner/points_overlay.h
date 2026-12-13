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

// "Show points live" on Windows (record 0010): a window over everything,
// the size of the shared screen, that only draws the points people make.
// It lets every click through ("transparent" to the mouse), never takes
// the keyboard and has no taskbar button. Windows needs no permission for
// this.

#ifndef RUNNER_POINTS_OVERLAY_H_
#define RUNNER_POINTS_OVERLAY_H_

#include <windows.h>

#include <string>
#include <vector>

class PointsOverlay {
 public:
  PointsOverlay();
  ~PointsOverlay();

  // Shows the overlay over the |screen|-th monitor (0 = the first).
  void Show(int screen);
  void Hide();

  // A point at (x, y), fractions of the screen, with its label.
  void AddPoint(double x, double y, const std::wstring& label);

 private:
  struct Point {
    double x;
    double y;
    std::wstring label;
    ULONGLONG until;  // when it disappears, in GetTickCount64 milliseconds
  };

  static LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wparam,
                                     LPARAM lparam);
  void Draw();
  void Expire();

  HWND window_ = nullptr;
  RECT area_{};
  std::vector<Point> points_;
  ULONG_PTR gdiplus_token_ = 0;
};

#endif  // RUNNER_POINTS_OVERLAY_H_
