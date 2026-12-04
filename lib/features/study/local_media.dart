import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/workspace.dart';
import '../../core/workspace_storage.dart';

class StudyMediaStore {
  StudyMediaStore._(this.workspace);

  static final _stores = Expando<StudyMediaStore>();
  static StudyMediaStore of(Workspace workspace) =>
      _stores[workspace] ??= StudyMediaStore._(workspace);
  static const maxFile = 524288;
  static const maxEncoded = 2800000;
  static const _storage = SecureWorkspaceStorage();

  final Workspace workspace;
  Future<void> _writes = Future.value();
  bool _deleted = false;
  String get _key => 'daymark.study.media.v1.${workspace.owner}';

  Future<Map<String, String>> _read() async {
    if (_deleted || workspace.demo) return {};
    final raw = await _storage.read(_key);
    if (raw == null || raw.length > maxEncoded) return {};
    return (jsonDecode(raw) as Map).cast<String, String>();
  }

  Future<Uint8List?> get(String card, String kind) async {
    try {
      await _writes;
      if (workspace.local) {
        return await workspace.localStorage!.media(card, kind);
      }
      final value = (await _read())['$card:$kind'];
      return value == null ? null : base64Decode(value);
    } catch (_) {
      return null;
    }
  }

  Future<void> set(String card, String kind, Uint8List? data) {
    if (workspace.demo || _deleted) return Future.value();
    final epoch = workspace.localEpoch;
    final operation = _writes.then((_) async {
      if (_deleted) return;
      if (data != null && data.length > maxFile) {
        throw const FormatException('File exceeds 512 KiB');
      }
      if (workspace.local) {
        await workspace.localStorage!.saveMedia(epoch, card, kind, data);
        return;
      }
      final files = await _read();
      if (data == null) {
        files.remove('$card:$kind');
      } else {
        files['$card:$kind'] = base64Encode(data);
      }
      final raw = jsonEncode(files);
      if (raw.length > maxEncoded) {
        throw const FormatException('Device attachment storage is full');
      }
      await _storage.write(_key, raw);
    });
    _writes = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<void> clear() async {
    if (!workspace.cloud) return;
    _deleted = true;
    await _writes;
    await _storage.remove(_key);
  }
}

class StudyMedia extends StatefulWidget {
  const StudyMedia(
    this.workspace,
    this.card, {
    super.key,
    this.editable = false,
  });
  final Workspace workspace;
  final String card;
  final bool editable;

  @override
  State<StudyMedia> createState() => _StudyMediaState();
}

class _StudyMediaState extends State<StudyMedia> {
  AudioPlayer? _player;
  Uint8List? image, audio;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    final store = StudyMediaStore.of(widget.workspace);
    final files = await Future.wait([
      store.get(widget.card, 'image'),
      store.get(widget.card, 'audio'),
    ]);
    if (mounted) {
      setState(() {
        image = files[0];
        audio = files[1];
      });
    }
  }

  void _notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _change(String kind, {bool remove = false}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      Uint8List? bytes;
      if (!remove) {
        final file = await FilePicker.pickFile(
          type: kind == 'image' ? FileType.image : FileType.audio,
        );
        if (!mounted || file == null) return;
        final length = await file.length();
        if (length == null || length > StudyMediaStore.maxFile) {
          throw const FormatException('File exceeds 512 KiB');
        }
        bytes = await file.readAsBytes();
        if (kind == 'image') {
          final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
          final codec = await ui.instantiateImageCodecWithSize(
            buffer,
            getTargetSize: (width, height) {
              if (width > 4096 || height > 4096) {
                throw const FormatException(
                  'Image dimensions exceed 4096 pixels',
                );
              }
              return const ui.TargetImageSize(width: 480);
            },
          );
          codec.dispose();
        }
      }
      if (!mounted) return;
      await StudyMediaStore.of(widget.workspace).set(widget.card, kind, bytes);
      await _read();
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (_) {
      if (mounted) {
        _notice(context.l('添付を保存できませんでした', 'Could not save the attachment'));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _play() async {
    final data = audio;
    if (data == null) return;
    try {
      final player = _player ??= AudioPlayer();
      if (player.state == PlayerState.playing) {
        await player.stop();
      } else {
        await player.play(BytesSource(data));
      }
    } catch (_) {
      if (mounted) {
        _notice(context.l('この形式を再生できません', 'This audio format could not play'));
      }
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (image case final Uint8List bytes)
        Image.memory(
          bytes,
          height: 180,
          fit: BoxFit.contain,
          cacheWidth: 600,
          semanticLabel: context.l('カードの画像', 'Card image'),
        ),
      Wrap(
        children: [
          if (audio != null)
            TextButton.icon(
              onPressed: _play,
              icon: const Icon(Icons.volume_up),
              label: Text(context.l('音声', 'Audio')),
            ),
          if (widget.editable && !widget.workspace.demo) ...[
            TextButton(
              onPressed: busy ? null : () => _change('image'),
              child: Text(context.l('画像を選ぶ', 'Choose image')),
            ),
            TextButton(
              onPressed: busy ? null : () => _change('audio'),
              child: Text(context.l('音声を選ぶ', 'Choose audio')),
            ),
            if (image != null)
              IconButton(
                tooltip: context.l('画像を削除', 'Remove image'),
                icon: const Icon(Icons.hide_image_outlined),
                onPressed: busy ? null : () => _change('image', remove: true),
              ),
            if (audio != null)
              IconButton(
                tooltip: context.l('音声を削除', 'Remove audio'),
                icon: const Icon(Icons.volume_off_outlined),
                onPressed: busy ? null : () => _change('audio', remove: true),
              ),
          ],
        ],
      ),
    ],
  );
}
