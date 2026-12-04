import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import 'classroom_import_data.dart';
import 'classroom_import_file.dart'
    if (dart.library.js_interop) 'classroom_import_file_web.dart';

typedef _ImportResult = ({int added, int updated});

Future<void> showClassroomImport(
  BuildContext context,
  Workspace workspace,
) async {
  final result = await showDialog<_ImportResult>(
    context: context,
    builder: (_) => _ClassroomImport(workspace),
  );
  if (result == null || !context.mounted) return;
  final (:added, :updated) = result;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        added + updated == 0
            ? context.l('取り込み対象の変更はありませんでした', 'No assignment changes to import')
            : context.l(
                '課題を $added 件追加し、締切を $updated 件更新しました',
                'Added $added assignments and updated $updated deadlines',
              ),
      ),
    ),
  );
}

class _ClassroomImport extends StatefulWidget {
  const _ClassroomImport(this.workspace);
  final Workspace workspace;

  @override
  State<_ClassroomImport> createState() => _ClassroomImportState();
}

class _ClassroomImportState extends State<_ClassroomImport> {
  final _text = TextEditingController();
  final _selected = <String>{};
  List<ClassroomImportEntry>? _entries;
  int _skipped = 0;
  int _unchanged = 0;
  bool _invalidFile = false;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _preview(ClassroomImportData data) {
    final workspace = widget.workspace;
    final syncedLinks = workspace
        .rows(Kind.task, archived: true)
        .map((row) => classroomAssignmentUrl(row.string('classroomUrl')))
        .whereType<Uri>()
        .toSet();
    final unique = <String, ClassroomImportEntry>{};
    for (final entry in data.entries) {
      final existing = workspace.get(entry.id);
      if (syncedLinks.contains(entry.link) ||
          (existing != null && entry.updateDeadline(existing) == null)) {
        continue;
      }
      unique.putIfAbsent(entry.id, () => entry);
    }
    setState(() {
      _skipped = data.skipped;
      _unchanged = data.entries.length - unique.length;
      _entries = unique.values.toList();
      _selected
        ..clear()
        ..addAll(unique.keys);
      _invalidFile = false;
    });
  }

  Future<void> _readFile() async {
    setState(() {
      _busy = true;
      _invalidFile = false;
    });
    try {
      final file = await pickClassroomCalendarFile();
      if (mounted && file != null) _preview(parseClassroomCalendar(file));
    } catch (_) {
      if (mounted) setState(() => _invalidFile = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final workspace = widget.workspace;
    final selected = _entries!
        .where((entry) => _selected.contains(entry.id))
        .toList();
    setState(() => _busy = true);
    final newEntries = selected
        .where((entry) => workspace.get(entry.id) == null)
        .toList();
    final added = await workspace.addRecords(
      newEntries.map((entry) => entry.toTask()),
    );
    var updated = 0;
    for (final entry in selected) {
      final current = workspace.get(entry.id);
      if (current == null) continue;
      final change = entry.updateDeadline(current);
      if (change != null) {
        await workspace.save(change, basedOnEditorVersion: true);
        updated++;
      }
    }
    if (mounted) Navigator.pop(context, (added: added, updated: updated));
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return AlertDialog(
      title: Text(
        context.l('Classroom の課題を取り込む', 'Import Classroom assignments'),
      ),
      scrollable: true,
      content: SizedBox(
        width: 560,
        child: entries == null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.l(
                      '「日付 時刻 課題名 リンク」の順に、1 行に 1 件ずつ貼り付けます。時刻とリンクは省略できます。',
                      'Paste one assignment per line. Enter the date, time, title and link in that order. Time and link are optional.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _text,
                    enabled: !_busy,
                    minLines: 4,
                    maxLines: 8,
                    maxLength: 100000,
                    decoration: InputDecoration(
                      labelText: context.l('課題一覧', 'Assignment list'),
                      hintText: context.l(
                        '2026-12-10 17:00 数学プリント',
                        '2026-12-10 17:00 Math worksheet',
                      ),
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (kIsWeb) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.upload_file_outlined),
                      label: Text(
                        context.l(
                          'カレンダーの .ics ファイルを選ぶ',
                          'Choose a calendar .ics file',
                        ),
                      ),
                      onPressed: _busy ? null : _readFile,
                    ),
                  ],
                  if (_invalidFile)
                    Text(
                      context.l(
                        '2 MB 以下の .ics ファイルを選んでください。',
                        'Choose an .ics file up to 2 MB.',
                      ),
                    ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.l(
                      '${_selected.length} 件を選択中',
                      '${_selected.length} selected',
                    ),
                  ),
                  if (_skipped != 0 || _unchanged != 0)
                    Text(
                      context.l(
                        '形式の対象外・上限超過 $_skipped 件、変更なし・重複 $_unchanged 件を除外しました。',
                        'Skipped $_skipped unsupported or excess entries and $_unchanged unchanged or duplicate entries.',
                      ),
                    ),
                  for (final entry in entries)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(entry.title),
                      subtitle: Text(
                        [
                          DateFormat.yMMMd(locale).format(entry.date.toLocal()),
                          if (!entry.allDay)
                            TimeOfDay.fromDateTime(
                              entry.date.toLocal(),
                            ).format(context),
                          if (entry.link != null) 'Classroom',
                          if (widget.workspace.get(entry.id) != null)
                            context.l('締切を更新', 'Update deadline'),
                        ].join(' · '),
                      ),
                      value: _selected.contains(entry.id),
                      onChanged: _busy
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                _selected.add(entry.id);
                              } else {
                                _selected.remove(entry.id);
                              }
                            }),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: Text(context.l('閉じる', 'Close')),
        ),
        if (entries == null)
          FilledButton(
            onPressed: _busy || _text.text.trim().isEmpty
                ? null
                : () => _preview(parsePastedClassroom(_text.text)),
            child: Text(context.l('確認する', 'Preview')),
          )
        else ...[
          TextButton(
            onPressed: _busy ? null : () => setState(() => _entries = null),
            child: Text(context.l('戻る', 'Back')),
          ),
          FilledButton(
            onPressed: _busy || _selected.isEmpty ? null : _save,
            child: Text(context.l('取り込む', 'Import')),
          ),
        ],
      ],
    );
  }
}
