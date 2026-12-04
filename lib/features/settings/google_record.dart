import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/config.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';

class GoogleRecordButton extends StatelessWidget {
  const GoogleRecordButton(this.workspace, this.record, {super.key});

  final Workspace workspace;
  final Record record;

  @override
  Widget build(BuildContext context) {
    final service = record.kind == Kind.event ? 'calendar' : 'tasks';
    if (!workspace.cloud || !AppConfig.googleSyncEnabled(service)) {
      return const SizedBox.shrink();
    }
    return TextButton.icon(
      icon: const Icon(Icons.sync_outlined),
      onPressed: () => showGoogleRecord(context, workspace, service, record.id),
      label: Text(context.l('Google 同期', 'Google sync')),
    );
  }
}

Future<void> showGoogleRecord(
  BuildContext context,
  Workspace workspace,
  String service,
  String recordId,
) => showDialog<void>(
  context: context,
  builder: (context) => _GoogleRecordDialog(workspace, service, recordId),
);

class _GoogleRecordDialog extends StatefulWidget {
  const _GoogleRecordDialog(this.workspace, this.service, this.recordId);

  final Workspace workspace;
  final String service, recordId;

  @override
  State<_GoogleRecordDialog> createState() => _GoogleRecordDialogState();
}

class _GoogleRecordDialogState extends State<_GoogleRecordDialog> {
  String? destination;
  String? message;
  bool working = false;
  late Future<Map<String, dynamic>> status = _request('targets');

  String get service => widget.service;

  Future<Map<String, dynamic>> _request(
    String action, [
    Map<String, String> values = const {},
  ]) async {
    final response = await widget.workspace.client!.functions
        .invoke(
          'google/$action',
          body: {'service': service, 'localId': widget.recordId, ...values},
        )
        .timeout(const Duration(seconds: 15));
    return (response.data as Map).cast<String, dynamic>();
  }

  Future<void> _change(String action, Map<String, String> body) async {
    setState(() {
      working = true;
      message = null;
    });
    try {
      final reply = await _request(action, body);
      if (!mounted) return;
      final state = reply['status'];
      if (const {'queued', 'sent', 'awaiting', 'resolved'}.contains(state)) {
        if (state == 'queued' ||
            (state == 'resolved' && body['choice'] == 'local')) {
          unawaited(widget.workspace.syncGoogleSoon(service));
        } else {
          unawaited(widget.workspace.sync());
        }
        setState(() => status = _request('targets'));
      } else {
        setState(() {
          message = switch (state) {
            'missing' => context.l(
              '項目を端末間で同期してから再試行してください。',
              'Wait for the item to sync between devices, then try again.',
            ),
            'unsupported' => context.l(
              'この項目は Google に送信できません。',
              'This item cannot be sent to Google.',
            ),
            'invalid_destination' => context.l(
              '保存先を確認できません。設定から同期して再試行してください。',
              'Sync from Settings, then choose a destination again.',
            ),
            _ => context.l(
              '連携状態を確認してください。',
              'Check the connection in Settings.',
            ),
          };
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message = context.l(
            '同期設定を保存できませんでした。',
            'Could not save the sync settings.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: status,
      builder: (context, snapshot) {
        final result = snapshot.data;
        final state = result?['state'];
        final options = [
          for (final choice in (result?['destinations'] as List? ?? []))
            if (choice case {
              'id': final String id,
              'label': final String label,
            })
              (id: id, label: label),
        ];
        final selection = options.any((item) => item.id == destination)
            ? destination
            : null;
        final canSend =
            result?['linked'] == true && state == 'local' && options.isNotEmpty;
        final text = switch (state) {
          'conflict' => context.l(
            '両方で変更されました。使用する版を選んでください。',
            'Both copies changed. Choose the version to keep.',
          ),
          'sent' => context.l(
            'この項目は Google と同期しています。',
            'This item syncs with Google.',
          ),
          'queued' => context.l(
            '次回の同期で Google に送信します。',
            'This item will be sent on the next sync.',
          ),
          'awaiting' => context.l(
            'Google 側で作成されたか確認中です。',
            'Checking whether Google created this item.',
          ),
          _ when snapshot.hasError => context.l(
            '連携状況を取得できませんでした。',
            'Could not load the connection status.',
          ),
          _ when result == null => context.l(
            '保存先を確認中',
            'Checking destinations',
          ),
          _ when result['linked'] != true => context.l(
            '設定の「アカウントと同期」から Google を連携してください。',
            'Connect Google under Account and sync in Settings.',
          ),
          _ when options.isEmpty => context.l(
            '設定から一度同期して、書き込み可能な保存先を取得してください。',
            'Sync from Settings to load writable destinations.',
          ),
          _ => context.l(
            'Google 側の保存先を選んでください。',
            'Choose a Google destination for this item.',
          ),
        };
        return AlertDialog(
          title: Text(
            service == 'calendar' ? 'Google Calendar' : 'Google Tasks',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text),
              if (canSend) ...[
                const SizedBox(height: 12),
                DropdownButton<String>(
                  value: selection,
                  isExpanded: true,
                  hint: Text(context.l('保存先', 'Destination')),
                  items: [
                    for (final item in options)
                      DropdownMenuItem(
                        value: item.id,
                        child: Text(
                          item.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: working
                      ? null
                      : (value) => setState(() => destination = value),
                ),
              ],
              if (message != null)
                Text(message!, style: TextStyle(color: context.colors.danger)),
              if (working) const LinearProgressIndicator(),
            ],
          ),
          actions: [
            TextButton(
              onPressed: working ? null : () => Navigator.pop(context),
              child: Text(context.l('閉じる', 'Close')),
            ),
            if (state == 'conflict') ...[
              TextButton(
                onPressed: working
                    ? null
                    : () => _change('resolve', {'choice': 'remote'}),
                child: Text(context.l('Google 版を使う', 'Keep Google version')),
              ),
              if (result?['canKeepLocal'] == true)
                FilledButton(
                  onPressed: working
                      ? null
                      : () => _change('resolve', {'choice': 'local'}),
                  child: Text(
                    context.l('Daymark 版を使う', 'Keep Daymark version'),
                  ),
                ),
            ],
            if (canSend)
              FilledButton(
                onPressed: working || selection == null
                    ? null
                    : () => _change('queue', {'collection': selection}),
                child: Text(
                  context.l('この項目を Google に送る', 'Send this item to Google'),
                ),
              ),
          ],
        );
      },
    );
  }
}
