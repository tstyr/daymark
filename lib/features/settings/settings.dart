import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../app/theme.dart';
import '../../core/config.dart';
import '../../core/modules.dart';
import '../../core/native_surface.dart';
import '../../core/plugins.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../focus/focus.dart';
import '../study/local_media.dart';
import '../focus/focus_view.dart';
import '../today/today.dart';
import 'google_record.dart';
import 'module_settings.dart';

class SettingsBody extends ConsumerWidget {
  const SettingsBody({super.key, required this.logout, this.switchWorkspace});
  final Future<void> Function() logout;
  final Future<void> Function()? switchWorkspace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final prefs = workspace.preferences;
    final email = workspace.client?.auth.currentUser?.email;
    void set(String key, Object? value) =>
        unawaited(workspace.save(workspace.preferences.change({key: value})));

    Widget choice(
      String caption,
      String field,
      String fallback,
      Map<String, String> options,
    ) => ListTile(
      title: Text(caption),
      trailing: DropdownButton<String>(
        value: options.containsKey(prefs.string(field))
            ? prefs.string(field)
            : fallback,
        underline: const SizedBox.shrink(),
        items: [
          for (final option in options.entries)
            DropdownMenuItem(value: option.key, child: Text(option.value)),
        ],
        onChanged: (value) {
          if (value != null) set(field, value);
        },
      ),
    );

    Widget duration(
      String label,
      String field,
      int fallback, {
      int limit = 1440,
      bool isMinutes = true,
    }) => ListTile(
      title: Text(label),
      trailing: Text(
        isMinutes
            ? context.l(
                '${prefs.number(field, fallback)} 分',
                '${prefs.number(field, fallback)} min',
              )
            : '${prefs.number(field, fallback)}',
      ),
      onTap: () async {
        final value = await editor<int>(
          context,
          MinutesEditor(
            prefs.number(field, fallback),
            limit: limit,
            label: isMinutes ? null : label,
          ),
        );
        if (value != null) set(field, value);
      },
    );

    Widget flag(String title, String field) => SwitchListTile(
      title: Text(title),
      value: prefs.flag(field),
      onChanged: (value) => set(field, value),
    );

    Widget group(String title, List<Widget> rows) => Padding(
      padding: const EdgeInsets.only(bottom: 23),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(title),
          Group(child: divided(context, rows)),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        group(context.l('外観', 'Appearance'), [
          ListTile(
            title: Text(context.l('機能管理', 'Manage features')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => editor<void>(context, const ModuleSettings()),
          ),
          choice(context.l('テーマ', 'Theme'), 'theme', 'system', {
            'system': context.l('システム連動', 'System'),
            'light': context.l('ライト', 'Light'),
            'dark': context.l('ダーク', 'Dark'),
            'amoled': 'AMOLED',
          }),
          choice(context.l('アクセントカラー', 'Accent color'), 'accent', 'blue', {
            'blue': context.l('ブルー', 'Blue'),
            'indigo': context.l('インディゴ', 'Indigo'),
            'green': context.l('グリーン', 'Green'),
            'gray': context.l('グレー', 'Gray'),
            if (!kIsWeb && Platform.isAndroid)
              'device': context.l('端末の配色', 'Device colors'),
            if (PluginCatalog(prefs).theme != null)
              'plugin': context.l('拡張機能の配色', 'Extension colors'),
          }),
          choice(context.l('言語', 'Language'), 'language', 'system', {
            'system': context.l('システム連動', 'System'),
            'ja': '日本語',
            'en': 'English',
          }),
          ListTile(
            title: Text(context.l('文字サイズ', 'Text size')),
            trailing: SizedBox(
              width: 125,
              child: DropdownButton<int>(
                isExpanded: true,
                value:
                    const [
                      90,
                      100,
                      110,
                      120,
                      130,
                      140,
                    ].contains(prefs.number('textScale'))
                    ? prefs.number('textScale')
                    : 100,
                items: [
                  for (final size in [90, 100, 110, 120, 130, 140])
                    DropdownMenuItem(value: size, child: Text('$size%')),
                ],
                onChanged: (value) {
                  if (value != null) set('textScale', value);
                },
              ),
            ),
          ),
          ListTile(
            title: Text(context.l('今日画面の構成', 'Customize Today')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => editor<void>(context, _TodayPreferences(workspace)),
          ),
        ]),
        if (workspace.modules.enabled(ModuleId.focus))
          group(context.l('集中', 'Focus'), [
            duration(context.l('集中時間', 'Focus duration'), 'work', 25),
            duration(context.l('短い休憩', 'Short break'), 'short', 5),
            duration(context.l('長い休憩', 'Long break'), 'long', 15),
            duration(
              context.l('長い休憩までの回数', 'Rounds before a long break'),
              'rounds',
              4,
              limit: 20,
              isMinutes: false,
            ),
            duration(
              context.l('Flowtime の作業と休憩の比率', 'Flowtime work to break ratio'),
              'flowRatio',
              5,
              limit: 20,
              isMinutes: false,
            ),
            flag(
              context.l('休憩を自動開始', 'Start breaks automatically'),
              'autoBreak',
            ),
            flag(
              context.l('次の集中を自動開始', 'Start focus automatically'),
              'autoWork',
            ),
            if (!kIsWeb)
              ListTile(
                title: Text(
                  context.l(
                    '通知をこの端末に切り替える',
                    'Toggle notifications on this device',
                  ),
                ),
                trailing: const Icon(Icons.notifications_outlined),
                onTap: () => NativeSurface.designate(workspace),
              ),
            flag(
              context.l('終了通知を無音にする', 'Mute completion notifications'),
              'muteNotification',
            ),
          ]),
        if (workspace.modules.enabled(ModuleId.planning))
          group(context.l('カレンダーと締切', 'Calendar and deadlines'), [
            flag(
              context.l('週の始まりを日曜日にする', 'Start the week on Sunday'),
              'sundayFirst',
            ),
            flag(
              context.l('締切を D−日数で表示', 'Use D−days for deadlines'),
              'deadlineCompact',
            ),
          ]),
        group(context.l('ワークスペース', 'Workspace'), [
          ListTile(
            leading: const Icon(Icons.storage_outlined),
            title: Text(context.l('保存モード', 'Storage mode')),
            subtitle: Text(switch (workspace.mode) {
              WorkspaceMode.local => context.l(
                'ローカル · この端末に保存',
                'Local · stored on this device',
              ),
              WorkspaceMode.cloud => context.l(
                'クラウド · Supabase と同期',
                'Cloud · syncs with Supabase',
              ),
              WorkspaceMode.demo => context.l(
                'デモ · サンプルデータ',
                'Demo · sample data',
              ),
            }),
          ),
          if (workspace.local)
            ListTile(
              title: Text(context.l('クラウド同期', 'Cloud sync')),
              subtitle: Text(
                context.l(
                  'ローカルのデータはこの端末に保存されます。クラウドに切り替えても転送されません。',
                  'Your local data stays on this device when you switch to a cloud workspace.',
                ),
              ),
            ),
          if (switchWorkspace != null)
            ListTile(
              leading: const Icon(Icons.swap_horiz),
              title: Text(context.l('ワークスペースを切り替える', 'Switch workspace')),
              onTap: workspace.hasUnsavedLocalEdits ? null : switchWorkspace,
            ),
        ]),
        if (workspace.cloud)
          group(context.l('アカウントと同期', 'Account and sync'), [
            ListTile(
              leading: const Icon(Icons.sync_rounded),
              title: Text(switch (workspace.syncStatus) {
                WorkspaceSync.clean =>
                  workspace.lastSync == null
                      ? context.l('同期', 'Sync')
                      : context.l('同期済み', 'Synced'),
                WorkspaceSync.pending => context.l('未同期', 'Pending'),
                WorkspaceSync.syncing => context.l('同期中', 'Syncing'),
                WorkspaceSync.conflict => context.l('同期競合', 'Sync conflict'),
                WorkspaceSync.offline => context.l('オフライン', 'Offline'),
                WorkspaceSync.error => context.l('同期エラー', 'Sync error'),
                WorkspaceSync.storageError => context.l(
                  '端末保存エラー',
                  'Device storage error',
                ),
              }),
              subtitle: workspace.lastSync == null
                  ? null
                  : Text(
                      context.l(
                        '最終同期 ${TimeOfDay.fromDateTime(workspace.lastSync!).format(context)}',
                        'Last sync ${TimeOfDay.fromDateTime(workspace.lastSync!).format(context)}',
                      ),
                    ),
              trailing: TextButton(
                onPressed: workspace.sync,
                child: Text(context.l('手動同期', 'Sync now')),
              ),
            ),
            if (workspace.modules.enabled(ModuleId.integrations)) ...[
              _GoogleSetting(workspace, 'calendar', 'Google Calendar'),
              _GoogleSetting(workspace, 'tasks', 'Google Tasks'),
            ],
            ListTile(
              leading: const Icon(Icons.logout_rounded),
              title: Text(context.l('ログアウト', 'Sign out')),
              subtitle: email == null ? null : Text(email),
              onTap: logout,
            ),
            ListTile(
              leading: Icon(
                Icons.person_remove_outlined,
                color: context.colors.danger,
              ),
              title: Text(context.l('アカウントを削除', 'Delete account')),
              onTap: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(
                      context.l('アカウントを削除しますか？', 'Delete your account?'),
                    ),
                    content: Text(
                      context.l(
                        'クラウド上のアプリデータと Google 連携を削除します。Google の元データは保持されます。',
                        'App data and Google connections will be removed. Your original Google records will be kept.',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(context.l('キャンセル', 'Cancel')),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: Text(context.l('削除', 'Delete')),
                      ),
                    ],
                  ),
                );
                if (confirmed != true || !context.mounted) return;
                final focus = ref.read(focusProvider);
                try {
                  await workspace.client!.functions.invoke(
                    'google/delete-account',
                  );
                  try {
                    await Future.wait([
                      workspace.clearCache(force: true),
                      focus.clearAccountCache(),
                      StudyMediaStore.of(workspace).clear(),
                    ]);
                  } finally {
                    await logout();
                  }
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          context.l(
                            'アカウントを削除できませんでした',
                            'Could not delete the account',
                          ),
                        ),
                      ),
                    );
                  }
                }
              },
            ),
          ]),
        group(context.l('データ管理', 'Data'), [
          for (final format in ['JSON', 'CSV'])
            ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title: Text(context.l('$format エクスポート', 'Export $format')),
              onTap: () => editor<void>(context, _Export(workspace, format)),
            ),
          ListTile(
            leading: const Icon(Icons.file_upload_outlined),
            title: Text(context.l('JSON インポート', 'Import JSON')),
            onTap: () => editor<void>(context, _Import(workspace)),
          ),
          if (workspace.cloud)
            ListTile(
              leading: const Icon(Icons.cleaning_services_outlined),
              title: Text(context.l('端末キャッシュを削除', 'Clear device cache')),
              onTap: workspace.pending > 0
                  ? null
                  : () => workspace.clearCache(),
            ),
          if (workspace.local) ...[
            _LocalStorageUsage(workspace),
            if (kIsWeb)
              ListTile(
                leading: const Icon(Icons.sd_storage_outlined),
                title: Text(
                  context.l('永続ストレージを要求', 'Request persistent storage'),
                ),
                subtitle: Text(
                  context.l(
                    'ブラウザーのデータ削除や容量不足で失われる場合があります。',
                    'Clearing browser data or running out of space can remove local data.',
                  ),
                ),
                onTap: () async {
                  final persisted = await workspace.localStorage!.database
                      .requestPersistence();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        persisted == true
                            ? context.l(
                                '永続ストレージを使用しています',
                                'Persistent storage enabled',
                              )
                            : context.l(
                                'このブラウザーでは永続ストレージが許可されませんでした',
                                'This browser did not grant persistent storage',
                              ),
                      ),
                    ),
                  );
                },
              ),
            ListTile(
              leading: Icon(
                Icons.delete_forever_outlined,
                color: context.colors.danger,
              ),
              title: Text(context.l('ローカルデータを削除', 'Delete local data')),
              onTap: () =>
                  _deleteLocal(context, ref.read(focusProvider), workspace),
            ),
          ],
        ]),
        group(context.l('アプリ情報', 'About'), [
          ListTile(
            leading: const BrandMark(size: 28),
            title: const Text(AppConfig.name),
            trailing: const Text(AppConfig.version),
          ),
          ListTile(
            title: Text(context.l('オープンソースライセンス', 'Open-source licenses')),
            onTap: () => showLicensePage(
              context: context,
              applicationName: AppConfig.name,
              applicationVersion: AppConfig.version,
            ),
          ),
          for (final (label, address) in [
            (context.l('ソースコード', 'Source code'), AppConfig.repositoryUrl),
            (
              context.l('サポート・不具合報告', 'Support and bug reports'),
              '${AppConfig.repositoryUrl}/issues',
            ),
            (
              context.l('プライバシー', 'Privacy'),
              AppConfig.privacyUrl.isEmpty
                  ? '${AppConfig.repositoryUrl}/blob/main/PRIVACY.md'
                  : AppConfig.privacyUrl,
            ),
            (context.l('利用条件', 'Terms of service'), AppConfig.termsUrl),
          ])
            if (Uri.tryParse(address)?.scheme == 'https')
              ListTile(
                title: Text(label),
                trailing: const Icon(Icons.open_in_new_rounded),
                onTap: () => launchUrl(
                  Uri.parse(address),
                  mode: LaunchMode.externalApplication,
                ),
              ),
        ]),
      ],
    );
  }

  Future<void> _deleteLocal(
    BuildContext context,
    FocusController focus,
    Workspace workspace,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          context.l('この端末のデータを削除しますか？', 'Delete data from this device?'),
        ),
        content: Text(
          context.l(
            'タスク、予定、教材、添付ファイル、集中履歴、設定を削除します。この操作は取り消せません。',
            'This permanently deletes local tasks, events, study materials, attachments, focus history, and preferences.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l('キャンセル', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l('削除', 'Delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    var removed = false;
    try {
      await focus.waitForLocalStorage();
      await workspace.deleteLocalData();
      await focus.refresh();
      removed = !workspace.storageError;
    } catch (_) {
      // The transaction preserves the previous data if it cannot commit.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          removed
              ? context.l('ローカルデータを削除しました', 'Local data deleted')
              : context.l('ローカルデータを削除できませんでした', 'Could not delete local data'),
        ),
      ),
    );
  }
}

class _LocalStorageUsage extends StatelessWidget {
  const _LocalStorageUsage(this.workspace);
  final Workspace workspace;

  @override
  Widget build(BuildContext context) => FutureBuilder<int>(
    future: workspace.localStorage!.database.usage(),
    builder: (context, snapshot) => ListTile(
      leading: const Icon(Icons.data_usage_rounded),
      title: Text(context.l('ローカルデータ使用量', 'Local storage used')),
      trailing: Text(switch (snapshot.data) {
        final int bytes when bytes >= 1024 * 1024 =>
          '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB',
        final int bytes => '${(bytes / 1024).toStringAsFixed(1)} KiB',
        null => snapshot.hasError ? context.l('取得できません', 'Unavailable') : '…',
      }),
    ),
  );
}

class _TodayPreferences extends ConsumerWidget {
  const _TodayPreferences(this.workspace);
  final Workspace workspace;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(workspaceProvider).preferences;
    final keys = orderedTodaySections(prefs).toList();
    final hidden = hiddenTodaySections(prefs);
    final compact = prefs.strings('todayCompact').toSet();
    return SizedBox(
      height: 470,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionLabel(context.l('今日画面の構成', 'Customize Today')),
            SwitchListTile(
              title: Text(context.l('空のセクションを隠す', 'Hide empty sections')),
              value: prefs.flag('hideEmptyToday'),
              onChanged: (value) => workspace.save(
                workspace.preferences.change({'hideEmptyToday': value}),
              ),
            ),
            Expanded(
              child: ReorderableListView.builder(
                itemCount: keys.length,
                buildDefaultDragHandles: false,
                onReorderItem: (old, next) {
                  keys.insert(next, keys.removeAt(old));
                  unawaited(
                    workspace.save(
                      workspace.preferences.change({'todayOrder': keys}),
                    ),
                  );
                },
                itemBuilder: (context, index) {
                  final key = keys[index];
                  return ListTile(
                    key: ValueKey(key),
                    title: Text(todaySectionName(context, key)),
                    leading: Checkbox(
                      value: !hidden.contains(key),
                      onChanged: (_) {
                        if (!hidden.add(key)) hidden.remove(key);
                        unawaited(
                          workspace.save(
                            workspace.preferences.change({
                              'todayHidden': hidden.toList(),
                              'todayQuickAddConfigured': true,
                            }),
                          ),
                        );
                      },
                    ),
                    trailing: Wrap(
                      children: [
                        if (sizableTodaySections.contains(key))
                          IconButton(
                            tooltip: compact.contains(key)
                                ? context.l('標準の高さ', 'Standard height')
                                : context.l('高さを縮める', 'Reduce height'),
                            icon: Icon(
                              compact.contains(key)
                                  ? Icons.unfold_more
                                  : Icons.unfold_less,
                            ),
                            onPressed: () {
                              if (!compact.add(key)) compact.remove(key);
                              workspace.save(
                                workspace.preferences.change({
                                  'todayCompact': compact.toList(),
                                }),
                              );
                            },
                          ),
                        ReorderableDragStartListener(
                          index: index,
                          child: const Padding(
                            padding: EdgeInsets.all(12),
                            child: Icon(Icons.drag_handle_rounded),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoogleSetting extends StatefulWidget {
  const _GoogleSetting(this.workspace, this.service, this.title);
  final Workspace workspace;
  final String service, title;
  @override
  State<_GoogleSetting> createState() => _GoogleSettingState();
}

class _GoogleSettingState extends State<_GoogleSetting>
    with WidgetsBindingObserver {
  bool linked = false, busy = true, error = false;
  bool serverAvailable = true;
  bool get available =>
      serverAvailable && AppConfig.googleSyncEnabled(widget.service);
  int conflicts = 0;
  Future<dynamic> request(String endpoint) async =>
      (await widget.workspace.client!.functions.invoke(
        'google/$endpoint',
        body: {'service': widget.service},
      )).data;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(status());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(status());
  }

  Future<void> status() async {
    try {
      final reply = await request('status') as Map;
      if (mounted) {
        final firstSync =
            reply['linked'] == true && !linked && reply['syncedAt'] == null;
        setState(() {
          linked = reply['linked'] == true;
          serverAvailable = reply['available'] != false;
          conflicts = (reply['conflicts'] as num?)?.toInt() ?? 0;
          busy = false;
          error = false;
        });
        if (firstSync && available) {
          unawaited(widget.workspace.syncGoogleSoon(widget.service));
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = true;
        });
      }
    }
  }

  Future<void> run(String command) async {
    if (command == 'conflicts') {
      await reviewConflicts();
      return;
    }
    setState(() {
      busy = true;
      error = false;
    });
    try {
      final response = await request(command) as Map;
      if (command == 'start') {
        final uri = Uri.parse(response['url'] as String);
        if (uri.scheme != 'https' ||
            uri.host != 'accounts.google.com' ||
            !await launchUrl(
              uri,
              mode: kIsWeb
                  ? LaunchMode.platformDefault
                  : LaunchMode.externalApplication,
              webOnlyWindowName: '_self',
            )) {
          throw StateError('Authorization unavailable');
        }
      } else {
        await widget.workspace.sync();
      }
      if (mounted) await status();
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = true;
        });
      }
    }
  }

  Future<void> reviewConflicts() async {
    final rows = request('conflicts');
    final selected = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.l('同期競合', 'Sync conflicts')),
        children: [
          FutureBuilder<dynamic>(
            future: rows,
            builder: (context, snapshot) {
              final items = snapshot.data;
              if (items is List && items.isNotEmpty) {
                return Column(
                  children: [
                    for (final row in items.whereType<Map>())
                      if (row['id'] is String)
                        ListTile(
                          title: Text(
                            row['title'] as String? ??
                                context.l('無題', 'Untitled'),
                          ),
                          subtitle: row['deleted'] == true
                              ? Text(
                                  context.l(
                                    'Daymark で削除済み',
                                    'Deleted in Daymark',
                                  ),
                                )
                              : null,
                          onTap: () =>
                              Navigator.pop(context, row['id'] as String),
                        ),
                  ],
                );
              }
              return Padding(
                padding: const EdgeInsets.all(16),
                child: Text(switch (snapshot.connectionState) {
                  ConnectionState.done when items is List => context.l(
                    '同期競合はありません。',
                    'No sync conflicts.',
                  ),
                  ConnectionState.done => context.l(
                    '同期競合を取得できませんでした。',
                    'Could not load sync conflicts.',
                  ),
                  _ => context.l('確認中', 'Checking'),
                }),
              );
            },
          ),
        ],
      ),
    );
    if (selected != null && mounted) {
      await showGoogleRecord(
        context,
        widget.workspace,
        widget.service,
        selected,
      );
    }
    if (mounted) await status();
  }

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(widget.title),
    subtitle: Text(
      error
          ? context.l('連携を確認できません', 'Connection unavailable')
          : busy
          ? context.l('確認中', 'Checking')
          : !available
          ? context.l('同期は停止中です', 'Sync is paused')
          : linked && conflicts != 0
          ? context.l('同期競合 $conflicts 件', '$conflicts sync conflicts')
          : linked
          ? context.l('接続済み', 'Connected')
          : context.l('未接続', 'Disconnected'),
    ),
    trailing: busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : linked
        ? PopupMenuButton<String>(
            onSelected: run,
            itemBuilder: (context) => [
              if (available)
                PopupMenuItem(
                  value: 'sync',
                  child: Text(context.l('同期する', 'Sync')),
                ),
              if (available && conflicts != 0)
                PopupMenuItem(
                  value: 'conflicts',
                  child: Text(context.l('同期競合を確認', 'Review sync conflicts')),
                ),
              PopupMenuItem(
                value: 'disconnect',
                child: Text(context.l('連携解除', 'Disconnect')),
              ),
            ],
          )
        : TextButton(
            onPressed: error
                ? status
                : available
                ? () => run('start')
                : null,
            child: Text(
              error ? context.l('再試行', 'Retry') : context.l('連携する', 'Connect'),
            ),
          ),
  );
}

class _Export extends StatefulWidget {
  const _Export(this.workspace, this.format);
  final Workspace workspace;
  final String format;
  @override
  State<_Export> createState() => _ExportState();
}

class _ExportState extends State<_Export> {
  late final Future<List<Record>> rows = widget.workspace.exportRows().then(
    (records) => widget.format == 'JSON'
        ? records
        : records.where((row) => !row.kind.name.startsWith('study')).toList(),
  );

  Future<void> save(String content) async {
    final extension = widget.format.toLowerCase();
    try {
      await FilePicker.saveFile(
        fileName: 'daymark-workspace.$extension',
        bytes: utf8.encode(content),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l('保存できませんでした', 'Could not save the export')),
        ),
      );
    }
  }

  String csv(String text) {
    final clean = RegExp(r'^[\s]*[=+@-]').hasMatch(text) ? "'$text" : text;
    return '"${clean.replaceAll('"', '""')}"';
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Record>>(
    future: rows,
    builder: (context, snapshot) {
      final records = snapshot.data;
      final content = records == null
          ? null
          : widget.format == 'JSON'
          ? const JsonEncoder.withIndent('  ').convert({
              'schema': 1,
              'records': records.map((row) => row.toJson()).toList(),
            })
          : [
              'kind,title,date,deadline',
              for (final row in records)
                [
                  row.kind.name,
                  row.title,
                  row.string('date'),
                  row.string('due'),
                ].map(csv).join(','),
            ].join('\r\n');
      return Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionLabel(
              context.l('${widget.format} エクスポート', 'Export ${widget.format}'),
            ),
            Text(
              widget.format == 'JSON'
                  ? widget.workspace.local
                        ? context.l(
                            '学習履歴と設定を含むレコードを書き出します。添付ファイル・タイマー・集中履歴は含まれません。',
                            'Exports records including study history and settings. Attachments, the timer, and focus history are excluded.',
                          )
                        : context.l(
                            '学習履歴と設定を含む現在のデータを書き出します。完全復元には対応していません。',
                            'Includes current records, study history and settings. Full restore is unavailable.',
                          )
                  : context.l(
                      'タイトルと日付の一覧です。学習データと本文は JSON で書き出せます。',
                      'Lists titles and dates. Export JSON for study data and full record contents.',
                    ),
            ),
            if (snapshot.hasError)
              Text(
                context.l('すべてのデータを取得できませんでした', 'Could not fetch all records'),
              )
            else if (content == null)
              const Center(child: CircularProgressIndicator())
            else ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: SingleChildScrollView(
                  child: SelectableText(
                    content.length > 12000
                        ? '${content.substring(0, 12000)}…'
                        : content,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => save(content),
                icon: const Icon(Icons.download_rounded, size: 17),
                label: Text(context.l('ファイルに保存', 'Save as file')),
              ),
              FilledButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: content));
                  if (context.mounted) Navigator.pop(context);
                },
                icon: const Icon(Icons.copy_rounded, size: 17),
                label: Text(context.l('コピー', 'Copy')),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _Import extends StatefulWidget {
  const _Import(this.workspace);
  final Workspace workspace;
  @override
  State<_Import> createState() => _ImportState();
}

class _ImportState extends State<_Import> {
  final source = TextEditingController();
  bool invalid = false, importing = false;
  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  Future<void> chooseFile() async {
    try {
      final selected = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (!mounted || selected == null) return;
      final length = await selected.length();
      if (length == null || length > 2000000) throw const FormatException();
      final bytes = await selected.readAsBytes();
      if (!mounted) return;
      source.text = utf8.decode(bytes);
      setState(() => invalid = false);
    } catch (_) {
      if (mounted) setState(() => invalid = true);
    }
  }

  Future<void> run() async {
    final List<Record> rows;
    try {
      if (source.text.length > 2000000) throw const FormatException();
      final data = jsonDecode(source.text);
      if (data is! Map ||
          data['schema'] != 1 ||
          data['records'] is! List ||
          (data['records'] as List).length > 500) {
        throw const FormatException();
      }
      rows = (data['records'] as List)
          .map((row) => Record.fromJson((row as Map).cast<String, dynamic>()))
          .where(
            (row) =>
                !row.deleted &&
                !row.kind.name.startsWith('study') &&
                row.kind != Kind.preference &&
                row.kind != Kind.habitLog,
          )
          .toList();
      final ids = {for (final row in rows) row.id};
      if (ids.length != rows.length ||
          rows.any(
            (row) =>
                row.title.trim().isEmpty ||
                row.title.length > 240 ||
                (row.kind == Kind.event &&
                    (row.time('start') == null ||
                        row.time('end') == null ||
                        !row.time('end')!.isAfter(row.time('start')!))),
          )) {
        throw const FormatException();
      }
    } catch (_) {
      setState(() => invalid = true);
      return;
    }
    setState(() => importing = true);
    final ids = {for (final row in rows) row.id: newId()};
    final sorted = [...rows]
      ..sort(
        (a, b) =>
            (a.kind == Kind.project
                    ? 0
                    : a.kind == Kind.task
                    ? 1
                    : 2)
                .compareTo(
                  b.kind == Kind.project
                      ? 0
                      : b.kind == Kind.task
                      ? 1
                      : 2,
                ),
      );
    final clean = <Record>[];
    for (final row in sorted) {
      final data = {...row.data}
        ..removeWhere(
          (key, _) =>
              key.startsWith('external') ||
              key.startsWith('google') ||
              key.startsWith('study') ||
              ['calendarName', 'readOnly', 'parentId'].contains(key),
        );
      for (final field in ['projectId', 'taskId']) {
        data[field] = ids[data[field]];
      }
      clean.add(Record(ids[row.id]!, row.kind, data));
    }
    if (widget.workspace.local) {
      final added = await widget.workspace.addRecords(clean);
      if (added != clean.length && mounted) {
        setState(() => importing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.l('端末に保存できませんでした', 'Could not save to this device'),
            ),
          ),
        );
        return;
      }
    } else {
      for (final row in clean) {
        await widget.workspace.save(row);
      }
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(context.l('JSON インポート', 'Import JSON')),
          if (widget.workspace.local) ...[
            Text(
              context.l(
                '予定、締切、タスク、プロジェクト、ノート、習慣を追加できます。教材は暗記画面のインポートから追加してください。',
                'Import events, deadlines, tasks, projects, notes, and habits. Use the Study importer for materials.',
              ),
            ),
            TextButton.icon(
              onPressed: importing ? null : chooseFile,
              icon: const Icon(Icons.file_open_outlined),
              label: Text(context.l('JSON ファイルを開く', 'Open JSON file')),
            ),
          ],
          TextField(
            controller: source,
            minLines: 5,
            maxLines: 8,
            decoration: InputDecoration(
              hintText: context.l('エクスポートした JSON を貼り付け', 'Paste exported JSON'),
              errorText: invalid
                  ? context.l('読み込めない JSON です', 'Unsupported JSON')
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: importing ? null : run,
            child: Text(context.l('追加する', 'Import')),
          ),
        ],
      ),
    ),
  );
}
