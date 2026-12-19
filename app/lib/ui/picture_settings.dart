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

// The picture's settings and how the connection copes (record 0012):
// - PictureSettingsEditor: the host's size, frame rate and Auto priority;
// - BandwidthBars: per viewer, "X / Y Mbit/s (using Z% of the estimated
//   bandwidth) Good", with a choice of units;
// - PictureInfo: what a viewer is told the host chose, and what arrives.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../stream/host_streaming.dart';
import '../stream/link_stats.dart';
import '../stream/stream_settings.dart';

/// The host's choice of size, frame rate and, in Auto, priority.
class PictureSettingsEditor extends StatelessWidget {
  const PictureSettingsEditor({
    super.key,
    required this.settings,
    required this.onChanged,
    this.source,
  });

  final ValueListenable<StreamSettings> settings;
  final ValueChanged<StreamSettings> onChanged;

  /// The captured screen's size, once known, to say what "full size" is.
  final (int, int)? source;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<StreamSettings>(
      valueListenable: settings,
      builder: (context, current, _) {
        final customSize =
            current.size != null &&
            current.size != StreamSettings.fullSize &&
            !StreamSettings.sizePresets.contains(current.size);
        final customFps =
            current.fps != null &&
            !StreamSettings.fpsPresets.contains(current.fps);
        final source = this.source;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Picture', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              'Size (the shorter side, as in 1080p). Never larger than the '
              'screen itself'
              '${source == null ? '' : ' (${source.$1} × ${source.$2})'}.',
              style: theme.textTheme.bodySmall,
            ),
            _Choices(
              children: [
                _choice(
                  'Auto',
                  current.size == null,
                  () => onChanged(current.copyWith(size: () => null)),
                ),
                for (final preset in StreamSettings.sizePresets)
                  _choice(
                    '${preset}p',
                    current.size == preset,
                    () => onChanged(current.copyWith(size: () => preset)),
                  ),
                _choice(
                  'Full size',
                  current.size == StreamSettings.fullSize,
                  () => onChanged(
                    current.copyWith(size: () => StreamSettings.fullSize),
                  ),
                ),
                _choice(
                  customSize ? 'Custom: ${current.size}p' : 'Custom…',
                  customSize,
                  () async {
                    final typed = await _askNumber(
                      context,
                      title: 'Picture size',
                      unit: 'p (pixels on the shorter side)',
                      min: StreamSettings.minSize,
                      max: StreamSettings.maxSize,
                      start: current.size,
                    );
                    if (typed != null) {
                      onChanged(current.copyWith(size: () => typed));
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Frame rate', style: theme.textTheme.bodySmall),
            _Choices(
              children: [
                _choice(
                  'Auto',
                  current.fps == null,
                  () => onChanged(current.copyWith(fps: () => null)),
                ),
                for (final preset in StreamSettings.fpsPresets)
                  _choice(
                    '$preset fps',
                    current.fps == preset,
                    () => onChanged(current.copyWith(fps: () => preset)),
                  ),
                _choice(
                  customFps ? 'Custom: ${current.fps} fps' : 'Custom…',
                  customFps,
                  () async {
                    final typed = await _askNumber(
                      context,
                      title: 'Frame rate',
                      unit: 'frames per second',
                      min: StreamSettings.minFps,
                      max: StreamSettings.maxFps,
                      start: current.fps,
                    );
                    if (typed != null) {
                      onChanged(current.copyWith(fps: () => typed));
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (current.isAuto) ...[
              Text(
                'When the network cannot carry everything, keep:',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              SegmentedButton<Priority>(
                showSelectedIcon: false,
                segments: [
                  for (final priority in Priority.values)
                    ButtonSegment(value: priority, label: Text(priority.label)),
                ],
                selected: {current.priority},
                onSelectionChanged: (chosen) =>
                    onChanged(current.copyWith(priority: chosen.first)),
              ),
              const SizedBox(height: 4),
            ],
            Text(_explain(current), style: theme.textTheme.bodySmall),
          ],
        );
      },
    );
  }

  static String _explain(StreamSettings settings) {
    if (settings.isAuto) {
      return 'Auto: picks the size for each viewer from the estimated '
          'bandwidth, planning to use about '
          '${(StreamSettings.autoShare * 100).round()}% of it (up to '
          '${StreamSettings.autoMaxSide} pixels on the longer side, '
          '${settings.maxFramerate} fps), and gives way as chosen below when '
          'the network gets worse.';
    }
    if (settings.size == null || settings.fps == null) {
      return 'What is on Auto gives way when the network cannot carry '
          'everything; what you chose stays as it is.';
    }
    return 'Both chosen: when the network cannot carry them, the picture '
        'gets blurrier or stutters. The bar below shows when that happens.';
  }

  static Widget _choice(String label, bool selected, VoidCallback onTap) =>
      ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
      );

  /// Asks for a whole number from [min] to [max]; null if cancelled.
  static Future<int?> _askNumber(
    BuildContext context, {
    required String title,
    required String unit,
    required int min,
    required int max,
    int? start,
  }) {
    final text = TextEditingController(
      text: start == null || start == StreamSettings.fullSize ? '' : '$start',
    );
    return showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, redraw) {
          final value = int.tryParse(text.text);
          final valid = value != null && value >= min && value <= max;
          return AlertDialog(
            title: Text(title),
            content: TextField(
              controller: text,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                suffixText: unit,
                helperText: 'From $min to $max',
                errorText: text.text.isEmpty || valid
                    ? null
                    : 'From $min to $max, please',
              ),
              onChanged: (_) => redraw(() {}),
              onSubmitted: (_) {
                if (valid) Navigator.pop(context, value);
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(context, value) : null,
                child: const Text('Use'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Choices extends StatelessWidget {
  const _Choices({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 6, runSpacing: 4, children: children);
}

/// How a connection is coping, from its share of the estimated bandwidth.
enum LinkHealth {
  good('Good', Colors.green),
  limit('At the limit', Colors.orange),
  tooMuch('Too much', Colors.red),
  unknown('Measuring…', Colors.grey);

  const LinkHealth(this.label, this.color);
  final String label;
  final Color color;

  static LinkHealth of(LinkReading reading) {
    // WebRTC had to make the picture smaller or slower for the bandwidth.
    if (reading.limit == 'bandwidth') return tooMuch;
    final share = reading.share;
    if (share == null) return unknown;
    if (share > 1.0) return tooMuch;
    if (share > 0.95) return limit;
    return good;
  }
}

/// One bar per viewer: what goes to them against WebRTC's estimate of what
/// the network can carry to them, in the chosen unit.
class BandwidthBars extends StatefulWidget {
  const BandwidthBars({super.key, required this.links, this.light = false});

  final ValueListenable<List<ViewerLink>> links;

  /// White text, for the black sharing page.
  final bool light;

  @override
  State<BandwidthBars> createState() => _BandwidthBarsState();
}

class _BandwidthBarsState extends State<BandwidthBars> {
  RateUnit _unit = RateUnit.megabits;

  @override
  void initState() {
    super.initState();
    RateUnit.load().then((unit) {
      if (mounted) setState(() => _unit = unit);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = widget.light
        ? const TextStyle(color: Colors.white70)
        : theme.textTheme.bodySmall;
    return ValueListenableBuilder<List<ViewerLink>>(
      valueListenable: widget.links,
      builder: (context, links, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Bandwidth',
                  style: widget.light
                      ? const TextStyle(color: Colors.white)
                      : theme.textTheme.titleSmall,
                ),
              ),
              DropdownButton<RateUnit>(
                value: _unit,
                isDense: true,
                dropdownColor: widget.light ? Colors.grey.shade900 : null,
                style: widget.light
                    ? const TextStyle(color: Colors.white)
                    : null,
                items: [
                  for (final unit in RateUnit.values)
                    DropdownMenuItem(value: unit, child: Text(unit.label)),
                ],
                onChanged: (unit) {
                  if (unit == null) return;
                  setState(() => _unit = unit);
                  unit.save().ignore();
                },
              ),
            ],
          ),
          if (links.isEmpty)
            Text('Nobody is watching, so nothing is sent.', style: style),
          for (final link in links) ...[
            const SizedBox(height: 6),
            _bar(link, style),
          ],
        ],
      ),
    );
  }

  Widget _bar(ViewerLink link, TextStyle? style) {
    final reading = link.reading;
    final health = LinkHealth.of(reading);
    final rate = reading.rate, estimate = reading.estimate;
    final share = reading.share;
    final String numbers;
    if (rate == null) {
      numbers = 'Starting…';
    } else if (estimate == null) {
      numbers =
          '${_unit.format(rate)} ${_unit.label} (estimating the '
          'bandwidth…)';
    } else {
      numbers =
          '${_unit.format(rate)} / ${_unit.format(estimate)} ${_unit.label} '
          '(using ${(share! * 100).round()}% of the estimated bandwidth)';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            style: style,
            children: [
              TextSpan(text: '${link.name}: $numbers '),
              TextSpan(
                text: health.label,
                style: TextStyle(
                  color: health.color,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: share == null ? 0 : share.clamp(0.0, 1.0),
            minHeight: 6,
            color: health.color,
            backgroundColor: widget.light
                ? Colors.white12
                : Theme.of(context).colorScheme.surfaceContainerHighest,
          ),
        ),
        if (reading.width != null && reading.fps != null)
          Text(
            'Sending ${reading.width} × ${reading.height} at '
            '${reading.fps!.round()} fps'
            '${reading.limit == 'cpu' ? ' (this device is too busy for more)' : ''}',
            style: style,
          ),
      ],
    );
  }
}

/// For viewers: what the host chose, and what arrives here.
class PictureInfo extends StatelessWidget {
  const PictureInfo({super.key, required this.chosen, required this.arriving});

  /// The host's settings as sent; null if the host has not said.
  final ValueListenable<Map<String, dynamic>?> chosen;
  final ValueListenable<LinkReading?> arriving;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([chosen, arriving]),
      builder: (context, _) {
        final json = chosen.value;
        final reading = arriving.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Picture', style: theme.textTheme.titleSmall),
            Text(
              json == null
                  ? 'The host has not said which size and frame rate they '
                        'chose.'
                  : 'The host chose: ${StreamSettings.fromJson(json).summary}',
              style: theme.textTheme.bodySmall,
            ),
            Text(
              reading?.width == null
                  ? 'Nothing has arrived yet.'
                  : 'Arriving here: ${reading!.width} × ${reading.height} at '
                        '${reading.fps?.round() ?? '?'} fps'
                        '${reading.videoRate == null ? '' : ', ${LinkReading.bits(reading.videoRate)}'}',
              style: theme.textTheme.bodySmall,
            ),
          ],
        );
      },
    );
  }
}
