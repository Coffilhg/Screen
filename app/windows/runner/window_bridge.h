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

// The Windows-only jobs, called from Dart through the "screen/window"
// method channel (lib/platform/window_bridge.dart):
// - picture-in-picture (record 0008): Windows has none for apps, so the
//   app's own window shrinks into a small corner window kept on top of
//   the others, and grows back;
// - "Show points live" (record 0010), see points_overlay.h.

#ifndef RUNNER_WINDOW_BRIDGE_H_
#define RUNNER_WINDOW_BRIDGE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

#include "points_overlay.h"

class WindowBridge {
 public:
  WindowBridge(flutter::BinaryMessenger* messenger, HWND window);

 private:
  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                  result);
  void EnterPip(double aspect);
  void ExitPip();

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool pip_ = false;
  WINDOWPLACEMENT saved_{sizeof(WINDOWPLACEMENT)};
  PointsOverlay overlay_;
};

#endif  // RUNNER_WINDOW_BRIDGE_H_
