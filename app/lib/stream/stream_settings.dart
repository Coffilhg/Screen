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

// What the host chooses for the picture: its size, its frame rate, and in
// Auto what to keep when the network cannot carry everything (record 0012).
// The same choice is sent to the viewers, so they can see it.

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What Auto keeps when the network cannot carry everything.
enum Priority {
  /// Frame rate and sharpness are lowered evenly.
  balanced('Balanced', 'balanced'),

  /// The frame rate is kept; the picture gets smaller first.
  smoothness('Smooth', 'smooth motion first'),

  /// The sharpness is kept; frames are dropped first.
  sharpness('Sharp', 'sharp picture first');

  const Priority(this.label, this.summary);

  /// The button's text.
  final String label;

  /// How viewers are told.
  final String summary;
}

class StreamSettings {
  const StreamSettings({
    this.size,
    this.fps,
    this.priority = Priority.balanced,
  });

  /// The picture's shorter side in pixels, as in "1080p". null: Auto;
  /// [fullSize]: the screen's own size.
  final int? size;

  /// Frames per second; null: Auto.
  final int? fps;

  final Priority priority;

  static const fullSize = 0;

  /// The sizes and frame rates offered in the menu, besides Auto, full
  /// size and a typed value.
  static const sizePresets = [480, 720, 1080, 1440];
  static const fpsPresets = [15, 24, 30, 60];

  /// What a typed value may be.
  static const minSize = 144, maxSize = 4320;
  static const minFps = 1, maxFps = 120;

  /// In Auto, the picture's longer side is at most this many pixels
  /// (record 0011): measured, Wi-Fi carried 3-6 Mbit/s, thin for a phone's
  /// 1080x2340, and cheaper phones' hardware decoders often stop at 1920.
  static const autoMaxSide = 1920;

  /// Both the size and the frame rate are on Auto.
  bool get isAuto => size == null && fps == null;

  /// The frame rate the video is held to. Auto allows 60 only when smooth
  /// motion comes first.
  int get maxFramerate =>
      fps ?? (isAuto && priority == Priority.smoothness ? 60 : 30);

  /// How much smaller than the captured picture ([width] x [height]) the
  /// video is sent. Never larger than the capture.
  ///
  /// [autoSide]: in Auto, the longer side picked from the bandwidth
  /// ([autoSideFor]).
  double scaleFor(int width, int height, {int autoSide = autoMaxSide}) {
    final shorter = math.min(width, height);
    final longer = math.max(width, height);
    final wanted = size;
    if (wanted == fullSize) return 1.0;
    final double targetShorter;
    if (wanted == null) {
      final side = math.min(autoSide, autoMaxSide);
      if (longer <= side) return 1.0;
      targetShorter = shorter * side / longer;
    } else {
      if (shorter <= wanted) return 1.0;
      targetShorter = wanted.toDouble();
    }
    return _evenScale(shorter, longer, targetShorter);
  }

  /// A scale close to (and not above) [targetShorter] that gives whole
  /// multiples of 8 on both sides with the screen's exact shape. Hardware
  /// video encoders refuse odd sizes (record 0012).
  static double _evenScale(int shorter, int longer, double targetShorter) {
    var aligned = targetShorter.floor() ~/ 8 * 8;
    for (var tries = 0; tries < 64 && aligned >= 16; tries++, aligned -= 8) {
      final other = longer * aligned / shorter;
      if (other == other.roundToDouble() && other.round() % 8 == 0) {
        return shorter / (aligned + _nudge);
      }
    }
    // An unusual shape with no exact size nearby: a multiple of 16 on the
    // shorter side, which encoders handle best.
    final sixteen = math.max(16, targetShorter.floor() ~/ 16 * 16);
    return shorter / (sixteen + _nudge);
  }

  // WebRTC cuts the scaled size down to a whole number: a hair over the
  // even size keeps 875.9999 from becoming an odd 875.
  static const _nudge = 0.01;

  /// The longer sides Auto chooses from.
  static const autoSides = [1920, 1600, 1280, 960, 720, 540, 360];

  /// About how many bits each pixel of each frame needs to look clean.
  /// 1920x886 at 30 fps then needs about 3 Mbit/s, which matches the
  /// measured steady 4-5 Mbit/s with headroom (record 0012).
  static const bitsPerPixel = 0.06;

  /// The share of WebRTC's bandwidth estimate Auto plans to use: the
  /// middle of the 75-95% the owner asked for (2026-12-19).
  static const autoShare = 0.85;

  /// In Auto, the largest longer side from [autoSides] whose picture fits
  /// in [autoShare] of the [estimate] (bits per second) at the frame rate
  /// it aims for, after the [sound]. A source of [width] x [height] gives
  /// the shape. Smooth motion plans for more frames, so it picks a smaller
  /// picture; sharp picture plans for fewer, so it picks a larger one and
  /// lets frames drop.
  int autoSideFor(num estimate, int width, int height, {num sound = 0}) {
    final longer = math.max(width, height);
    final shorter = math.min(width, height);
    final frames = plannedFps;
    final budget = estimate * autoShare - sound;
    for (final side in autoSides) {
      final long = math.min(side, longer);
      final pixels = long * (long * shorter / longer);
      if (pixels * frames * bitsPerPixel <= budget) return side;
    }
    return autoSides.last;
  }

  /// What WebRTC may give up when the network cannot carry everything:
  /// only frames, never the size. Screen picks the size itself (Auto's
  /// steps), always in multiples of 8 with the screen's exact shape.
  /// WebRTC's own resizing made a 192x427 picture on a phone; the hardware
  /// encoder refused the odd 427, and WebRTC fell back to a software codec
  /// the phone could not keep up with (record 0012).
  RTCDegradationPreference get degradation {
    if (size == null || fps == null) {
      return RTCDegradationPreference.MAINTAIN_RESOLUTION;
    }
    // Both chosen: neither may change, only the compression. flutter_webrtc
    // on Windows does not pass this value on, so there the size is kept.
    return Platform.isWindows
        ? RTCDegradationPreference.MAINTAIN_RESOLUTION
        : RTCDegradationPreference.MAINTAIN_FRAMERATE_AND_RESOLUTION;
  }

  /// The frame rate Auto plans the size for: smooth motion plans for many
  /// frames (so a smaller picture), sharp picture for few (a larger one,
  /// and frames may drop).
  int get plannedFps =>
      fps ??
      switch (priority) {
        Priority.balanced => 30,
        Priority.smoothness => maxFramerate,
        Priority.sharpness => 15,
      };

  String get sizeLabel => switch (size) {
    null => 'Auto',
    fullSize => 'Full size',
    final int pixels => '${pixels}p',
  };

  String get fpsLabel => fps == null ? 'Auto' : '$fps fps';

  /// For example "Size Auto · Frame rate 30 fps", with the priority when
  /// it applies.
  String get summary =>
      'Size $sizeLabel · Frame rate $fpsLabel'
      '${isAuto ? ' · ${priority.summary}' : ''}';

  /// A copy with some parts changed. The size and frame rate are passed as
  /// functions so that "change it to Auto" (null) differs from "leave it".
  StreamSettings copyWith({
    int? Function()? size,
    int? Function()? fps,
    Priority? priority,
  }) => StreamSettings(
    size: size == null ? this.size : size(),
    fps: fps == null ? this.fps : fps(),
    priority: priority ?? this.priority,
  );

  Map<String, Object?> toJson() => {
    'size': size ?? 'auto',
    'fps': fps ?? 'auto',
    'priority': priority.name,
  };

  /// Reads what [toJson] wrote; anything unexpected becomes Auto.
  factory StreamSettings.fromJson(Map<String, dynamic>? json) {
    int? number(Object? value, int min, int max) =>
        value is int && value >= min && value <= max ? value : null;
    final size = json?['size'];
    return StreamSettings(
      size: size == fullSize ? fullSize : number(size, minSize, maxSize),
      fps: number(json?['fps'], minFps, maxFps),
      priority: Priority.values.firstWhere(
        (priority) => priority.name == json?['priority'],
        orElse: () => Priority.balanced,
      ),
    );
  }

  /// The host's last choice, kept on this device.
  static Future<StreamSettings> load() async {
    final preferences = await SharedPreferences.getInstance();
    return StreamSettings.fromJson({
      'size': preferences.getInt('stream.size'),
      'fps': preferences.getInt('stream.fps'),
      'priority': preferences.getString('stream.priority'),
    });
  }

  Future<void> save() async {
    final preferences = await SharedPreferences.getInstance();
    // -1 stands for Auto in the stored settings.
    await preferences.setInt('stream.size', size ?? -1);
    await preferences.setInt('stream.fps', fps ?? -1);
    await preferences.setString('stream.priority', priority.name);
  }

  @override
  bool operator ==(Object other) =>
      other is StreamSettings &&
      other.size == size &&
      other.fps == fps &&
      other.priority == priority;

  @override
  int get hashCode => Object.hash(size, fps, priority);
}

/// The units the bandwidth can be shown in.
enum RateUnit {
  megabits('Mbit/s', 1e6),
  kilobits('kbit/s', 1e3),
  megabytes('MB/s', 8e6),
  kilobytes('kB/s', 8e3);

  const RateUnit(this.label, this.bitsPerUnit);
  final String label;
  final double bitsPerUnit;

  /// [bits] per second in this unit, without the label: "4.50", "560".
  String format(num bits) {
    final value = bits / bitsPerUnit;
    if (value >= 100) return value.round().toString();
    if (value >= 10) return value.toStringAsFixed(1);
    return value.toStringAsFixed(2);
  }

  static Future<RateUnit> load() async {
    final preferences = await SharedPreferences.getInstance();
    final name = preferences.getString('stream.unit');
    return RateUnit.values.firstWhere(
      (unit) => unit.name == name,
      orElse: () => RateUnit.megabits,
    );
  }

  Future<void> save() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('stream.unit', name);
  }
}
