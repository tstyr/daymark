import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../tasks/tasks.dart';

class AmbientMix {
  static const layers = ['white', 'pink', 'brown'];
  final _players = <String, AudioPlayer>{};
  final playback = ValueNotifier<(bool, bool)>((false, false));
  Future<void> _changes = Future.value();
  bool _closed = false;
  (bool, List<int>)? _last;
  final error = ValueNotifier<bool>(false);
  (Record, bool, bool)? _config;

  void playbackMode({bool? manual, bool? automatic}) {
    playback.value = (
      manual ?? playback.value.$1,
      automatic ?? playback.value.$2,
    );
    final config = _config;
    if (config != null) apply(config.$1, config.$2, config.$3);
  }

  void apply(Record settings, bool work, bool breaking) {
    if (_closed) return;
    _config = (settings, work, breaking);
    final play =
        (playback.value.$1 || (playback.value.$2 && work)) &&
        !(settings.flag('ambientPauseBreak') && breaking);
    final levels = [
      for (final layer in layers)
        settings.number('ambient_$layer').clamp(0, 100),
    ];
    final previous = _last;
    if (previous != null &&
        previous.$1 == play &&
        previous.$2.indexed.every((value) => levels[value.$1] == value.$2)) {
      return;
    }
    _last = (play, levels);
    _changes = _changes.then((_) async {
      if (_closed) return;
      try {
        for (var index = 0; index < layers.length; index++) {
          final layer = layers[index];
          final level = levels[index];
          final playing = _players[layer];
          if (!play || level == 0) {
            if (playing != null) {
              _players.remove(layer);
              await playing.dispose();
            }
          } else if (playing != null) {
            await playing.setVolume(level / 100);
          } else {
            final player = AudioPlayer();
            _players[layer] = player;
            await player.setReleaseMode(ReleaseMode.loop);
            await player.play(
              AssetSource('audio/$layer.wav'),
              volume: level / 100,
            );
          }
        }
        if (!_closed) error.value = false;
      } catch (_) {
        _last = null;
        final players = _players.values.toList();
        _players.clear();
        for (final player in players) {
          try {
            await player.dispose();
          } catch (_) {}
        }
        if (!_closed) error.value = true;
      }
    });
  }

  void close() {
    _closed = true;
    playback.dispose();
    error.dispose();
    unawaited(
      _changes.whenComplete(() async {
        for (final player in _players.values) {
          try {
            await player.dispose();
          } catch (_) {}
        }
        _players.clear();
      }),
    );
  }
}

class AmbientPanel extends StatefulWidget {
  const AmbientPanel(this.workspace, this.mix, {super.key});
  final Workspace workspace;
  final AmbientMix mix;
  @override
  State<AmbientPanel> createState() => _AmbientPanelState();
}

class _AmbientPanelState extends State<AmbientPanel> {
  final preview = <String, double>{};

  @override
  Widget build(BuildContext context) {
    final store = widget.workspace;
    final prefs = store.preferences;
    void update(Map<String, dynamic> values) =>
        unawaited(store.save(store.preferences.change(values)));
    String label(String layer) => switch (layer) {
      'white' => context.l('ホワイトノイズ', 'White noise'),
      'pink' => context.l('ピンクノイズ', 'Pink noise'),
      _ => context.l('ブラウンノイズ', 'Brown noise'),
    };
    final presets = store.rows(Kind.ambientPreset);
    return Group(
      child: Column(
        children: [
          ValueListenableBuilder(
            valueListenable: widget.mix.playback,
            builder: (context, playback, _) => SwitchListTile(
              title: Text(context.l('この端末で再生', 'Play on this device')),
              value: playback.$1,
              onChanged: (value) {
                if (value &&
                    AmbientMix.layers.every(
                      (layer) => prefs.number('ambient_$layer') == 0,
                    )) {
                  update({'ambient_pink': 25});
                }
                widget.mix.playbackMode(manual: value);
              },
            ),
          ),
          for (final layer in AmbientMix.layers)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Flexible(flex: 2, child: Text(label(layer))),
                  Expanded(
                    flex: 3,
                    child: Slider(
                      value:
                          preview[layer] ??
                          prefs
                              .number('ambient_$layer')
                              .clamp(0, 100)
                              .toDouble(),
                      max: 100,
                      divisions: 20,
                      semanticFormatterCallback: (value) =>
                          '${label(layer)} ${value.round()}%',
                      onChanged: (value) =>
                          setState(() => preview[layer] = value),
                      onChangeEnd: (value) {
                        update({'ambient_$layer': value.round()});
                        setState(() => preview.remove(layer));
                      },
                    ),
                  ),
                ],
              ),
            ),
          ValueListenableBuilder(
            valueListenable: widget.mix.playback,
            builder: (context, playback, _) => SwitchListTile(
              title: Text(context.l('集中開始時に再生', 'Play during focus')),
              value: playback.$2,
              onChanged: (value) {
                if (value &&
                    AmbientMix.layers.every(
                      (layer) => prefs.number('ambient_$layer') == 0,
                    )) {
                  update({'ambient_pink': 25});
                }
                widget.mix.playbackMode(automatic: value);
              },
            ),
          ),
          SwitchListTile(
            title: Text(context.l('休憩中に停止', 'Stop during breaks')),
            value: prefs.flag('ambientPauseBreak'),
            onChanged: (value) => update({'ambientPauseBreak': value}),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: widget.mix.error,
            builder: (context, error, _) => error
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      context.l(
                        '環境音を再生できませんでした',
                        'Could not play ambient audio',
                      ),
                      style: TextStyle(color: context.colors.danger),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final row in presets)
                  InputChip(
                    label: Text(row.title),
                    onPressed: () => update({
                      for (final layer in AmbientMix.layers)
                        'ambient_$layer': row.number(layer),
                    }),
                    onDeleted: () => deleteRow(context, store, row),
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: Text(context.l('ミックスを保存', 'Save mix')),
                  onPressed: () async {
                    var name = '';
                    final value = await editor<String>(
                      context,
                      Builder(
                        builder: (context) => Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextField(
                                autofocus: true,
                                maxLength: 80,
                                onChanged: (value) => name = value.trim(),
                                decoration: InputDecoration(
                                  labelText: context.l('プリセット名', 'Preset name'),
                                ),
                              ),
                              FilledButton(
                                onPressed: () {
                                  if (name.isNotEmpty) {
                                    Navigator.pop(context, name);
                                  }
                                },
                                child: Text(context.l('保存', 'Save')),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                    if (value != null) {
                      await store.save(
                        Record.create(Kind.ambientPreset, {
                          'title': value,
                          for (final layer in AmbientMix.layers)
                            layer: store.preferences.number('ambient_$layer'),
                        }),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
