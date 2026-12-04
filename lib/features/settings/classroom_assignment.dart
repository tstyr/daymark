import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import 'classroom_pdf.dart'
    if (dart.library.js_interop) 'classroom_pdf_web.dart';

bool isClassroomTask(Record task) =>
    task.kind == Kind.task &&
    task.flag('readOnly') &&
    task.string('classroomCourse').isNotEmpty;

String classroomStatus(BuildContext context, Record task) {
  final state = switch (task.string('classroomStatus')) {
    'NEW' || 'CREATED' => context.l('未提出', 'Not submitted'),
    'TURNED_IN' => context.l('提出済み', 'Submitted'),
    'RETURNED' => context.l('返却済み', 'Returned'),
    'RECLAIMED_BY_STUDENT' => context.l('提出を取り消し済み', 'Submission withdrawn'),
    _ => context.l('提出状況のデータなし', 'Submission status unavailable'),
  };
  return task.flag('classroomLate')
      ? '$state · ${context.l('期限超過', 'Late')}'
      : state;
}

Future<void> showClassroomAssignment(
  BuildContext context,
  Workspace workspace,
  Record task,
) => showDialog<void>(
  context: context,
  builder: (context) {
    final due = task.time('due');
    final date = due ?? task.time('date');
    final locale = Localizations.localeOf(context).toLanguageTag();
    final source = _safeLink(task.string('classroomUrl'));
    final materials = task.data['classroomMaterials'] as List? ?? const [];
    return AlertDialog(
      title: Text(task.title),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(task.string('classroomCourse')),
            const SizedBox(height: 8),
            Text(classroomStatus(context, task)),
            if (date != null)
              Text(
                [
                  context.l('締切', 'Due'),
                  DateFormat.yMMMd(locale).format(date),
                  if (due != null) TimeOfDay.fromDateTime(due).format(context),
                ].join(' '),
              ),
            if (task.string('details').isNotEmpty) ...[
              const SizedBox(height: 16),
              SelectableText(task.string('details')),
            ],
            if (materials.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                context.l('添付資料', 'Attachments'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final item in materials)
                if (item case {
                  'title': final String title,
                  'url': final String url,
                })
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.attach_file),
                    title: Text(title),
                    onTap: () {
                      final uri = _safeLink(url);
                      if (uri != null) {
                        launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                    subtitle: kIsWeb && item['id'] is String && !workspace.demo
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => _showPdf(
                                context,
                                workspace,
                                task.id,
                                item['id'] as String,
                                title,
                                _safeLink(url),
                              ),
                              icon: const Icon(Icons.picture_as_pdf_outlined),
                              label: Text(
                                context.l('PDF をプレビュー', 'Preview PDF'),
                              ),
                            ),
                          )
                        : null,
                  ),
            ],
          ],
        ),
      ),
      actions: [
        if (source?.host == 'classroom.google.com')
          TextButton(
            onPressed: () =>
                launchUrl(source!, mode: LaunchMode.externalApplication),
            child: Text(context.l('Classroom で開く', 'Open in Classroom')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l('閉じる', 'Close')),
        ),
      ],
    );
  },
);

Uri? _safeLink(String value) {
  final url = Uri.tryParse(value);
  return url?.scheme == 'https' && url!.host.isNotEmpty && url.userInfo.isEmpty
      ? url
      : null;
}

Future<void> _showPdf(
  BuildContext context,
  Workspace workspace,
  String task,
  String file,
  String title,
  Uri? source,
) {
  final pdf = _loadPdf(workspace, task, file);
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      content: SizedBox(
        width: 900,
        height: MediaQuery.sizeOf(context).height * 0.68,
        child: FutureBuilder<Uint8List>(
          future: pdf,
          builder: (context, snapshot) {
            if (snapshot.data case final bytes?) {
              return ClassroomPdf(bytes, title);
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final status = switch (snapshot.error) {
              FunctionException(:final status) => status,
              _ => 0,
            };
            return Center(
              child: Text(switch (status) {
                428 => context.l(
                  '設定 → アカウントと同期で「Classroom の PDF 閲覧」を連携してください。',
                  'Connect Classroom PDF preview under Settings → Account and sync.',
                ),
                403 || 404 => context.l(
                  'このファイルを閲覧できません。Google Drive でアクセス権を確認してください。',
                  'Check your access to this file in Google Drive.',
                ),
                413 => context.l(
                  'このファイルは Daymark のプレビュー対象サイズを超えています。',
                  'This file exceeds the size allowed for previews.',
                ),
                415 => context.l(
                  'Google Drive でこの添付資料を開けます。',
                  'Open this attachment in Google Drive.',
                ),
                _ => context.l('PDF を読み込めませんでした。', 'Could not load this PDF.'),
              }),
            );
          },
        ),
      ),
      actions: [
        if (source != null)
          TextButton(
            onPressed: () =>
                launchUrl(source, mode: LaunchMode.externalApplication),
            child: Text(context.l('Google Drive で開く', 'Open in Google Drive')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l('閉じる', 'Close')),
        ),
      ],
    ),
  );
}

Future<Uint8List> _loadPdf(
  Workspace workspace,
  String task,
  String file,
) async {
  final result = await workspace.client!.functions
      .invoke(
        'google/attachment',
        body: {'service': 'classroom-files', 'localId': task, 'file': file},
      )
      .timeout(const Duration(seconds: 60));
  final bytes = result.data;
  if (bytes is! Uint8List ||
      bytes.length < 5 ||
      String.fromCharCodes(bytes.take(5)) != '%PDF-') {
    throw const FormatException('Invalid PDF');
  }
  return bytes;
}
