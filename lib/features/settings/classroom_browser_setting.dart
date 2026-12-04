import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/workspace.dart';

class ClassroomBrowserSetting extends StatelessWidget {
  const ClassroomBrowserSetting(this.workspace, {super.key});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(
      context.l('Classroom の Chrome 拡張機能', 'Classroom Chrome extension'),
    ),
    subtitle: Text(
      context.l('開いている ToDo を定期取り込み', 'Import from an open ToDo tab'),
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => showDialog<void>(
      context: context,
      builder: (_) => _BrowserConnection(workspace),
    ),
  );
}

class _BrowserConnection extends StatefulWidget {
  const _BrowserConnection(this.workspace);
  final Workspace workspace;

  @override
  State<_BrowserConnection> createState() => _BrowserConnectionState();
}

class _BrowserConnectionState extends State<_BrowserConnection> {
  late Future<Map<String, dynamic>> _status = _request('status');
  String? _code;
  bool _busy = false;
  bool _failed = false;

  Future<Map<String, dynamic>> _request(String action) async {
    final result = await widget.workspace.client!.functions
        .invoke('google/browser-pair', body: {'action': action})
        .timeout(const Duration(seconds: 15));
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<void> _change(String action) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final result = await _request(action);
      if (!mounted) return;
      setState(() {
        _code = result['code'] as String?;
        _status = _request('status');
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.l('接続コードをコピーしました', 'Connection code copied')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _status,
    builder: (context, snapshot) {
      final connected = snapshot.data?['linked'] == true;
      final rawSync = snapshot.data?['syncedAt'];
      final synced = rawSync is String
          ? DateTime.tryParse(rawSync)?.toLocal()
          : null;
      final locale = Localizations.localeOf(context).toLanguageTag();
      return AlertDialog(
        scrollable: true,
        title: Text(
          context.l('Classroom の Chrome 拡張機能', 'Classroom Chrome extension'),
        ),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l(
                  '拡張機能に接続コードを入力し、Classroom の「ToDo → 割り当て済み」で同期元を設定します。そのタブを開いている間、15 分ごとに課題と締切を確認します。',
                  'Enter the connection code in the extension and select Classroom’s assigned ToDo tab. The extension checks assignments and deadlines every 15 minutes while that tab is open.',
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => launchUrl(
                  Uri.base.resolve(
                    '/downloads/daymark-classroom-extension.zip',
                  ),
                ),
                icon: const Icon(Icons.download_outlined),
                label: Text(context.l('拡張機能をダウンロード', 'Download extension')),
              ),
              if (connected)
                Text(
                  synced == null
                      ? context.l('初回の同期を待っています', 'Waiting for the first sync')
                      : [
                          context.l('最終取り込み', 'Last import'),
                          DateFormat.yMMMd(locale).add_jm().format(synced),
                        ].join(' '),
                ),
              if (_code case final code?) ...[
                const SizedBox(height: 16),
                SelectableText(code),
                TextButton.icon(
                  onPressed: () => _copy(code),
                  icon: const Icon(Icons.copy_rounded),
                  label: Text(context.l('接続コードをコピー', 'Copy connection code')),
                ),
              ],
              if (snapshot.hasError || _failed)
                Text(
                  context.l('接続を確認できませんでした', 'Could not check the connection'),
                ),
              if (_busy) const LinearProgressIndicator(),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(context.l('閉じる', 'Close')),
          ),
          if (connected)
            TextButton(
              onPressed: _busy ? null : () => _change('revoke'),
              child: Text(context.l('接続を解除', 'Disconnect')),
            ),
          FilledButton(
            onPressed: _busy || !snapshot.hasData
                ? null
                : () => _change('issue'),
            child: Text(
              connected
                  ? context.l('コードを再発行', 'Replace connection code')
                  : context.l('接続コードを発行', 'Create connection code'),
            ),
          ),
        ],
      );
    },
  );
}
