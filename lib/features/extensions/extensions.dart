import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/modules.dart';
import '../../core/plugin_manifest.dart';
import '../../core/plugins.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../study/import_view.dart';

class ExtensionsBody extends ConsumerWidget {
  const ExtensionsBody({super.key});

  Future<void> _install(BuildContext context, Workspace workspace) async {
    await editor<void>(context, _InstallManifest(workspace));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final catalog = PluginCatalog(workspace.preferences);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          title: Text(context.l('セーフモード', 'Safe mode')),
          subtitle: Text(
            context.l(
              'インストール済み拡張機能の動作を一時停止します',
              'Pause all installed extensions',
            ),
          ),
          value: catalog.safeMode,
          onChanged: (value) => workspace.save(
            workspace.preferences.change({'pluginSafeMode': value}),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => _install(context, workspace),
            icon: const Icon(Icons.add),
            label: Text(context.l('マニフェストを追加', 'Add manifest')),
          ),
        ),
        const SizedBox(height: 12),
        for (final id in catalog.invalid)
          ListTile(
            title: Text(id),
            subtitle: Text(context.l('読み込めないマニフェスト', 'Invalid manifest')),
            trailing: IconButton(
              tooltip: context.l('削除', 'Remove'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () => workspace.save(
                PluginCatalog(workspace.preferences).uninstall(id),
              ),
            ),
          ),
        for (final entry in catalog.installed.entries)
          _PluginCard(
            workspace,
            entry.key,
            entry.value,
            catalog.issue(entry.key),
          ),
        if (catalog.installed.isEmpty && catalog.invalid.isEmpty)
          EmptyState(
            context.l('拡張機能はありません', 'No installed extensions'),
            icon: Icons.extension_outlined,
          ),
      ],
    );
  }
}

class _PluginCard extends StatelessWidget {
  const _PluginCard(this.workspace, this.id, this.plugin, this.issue);
  final Workspace workspace;
  final String id;
  final InstalledPlugin plugin;
  final String? issue;

  @override
  Widget build(BuildContext context) {
    final catalog = PluginCatalog(workspace.preferences);
    final manifest = plugin.manifest;
    bool available(PluginCapability capability) =>
        catalog.contributions(capability).any((item) => item.$1 == id);
    return ExpansionTile(
      title: Text(manifest.name),
      subtitle: Text('${manifest.version} · ${manifest.raw['author']}'),
      children: [
        ListTile(
          title: Text(manifest.raw['description'] as String),
          subtitle: Text('$id · ${manifest.raw['license']}'),
        ),
        SwitchListTile(
          title: Text(context.l('有効にする', 'Enable')),
          subtitle: issue == null ? null : Text(issue!),
          value: plugin.enabled,
          onChanged: (value) => workspace.save(
            PluginCatalog(
              workspace.preferences,
            ).configure(id, enabled: value, grants: plugin.grants),
          ),
        ),
        for (final permission in manifest.permissions)
          CheckboxListTile(
            title: Text(_permissionName(context, permission)),
            value: plugin.grants.contains(permission),
            onChanged: (value) {
              final current = PluginCatalog(workspace.preferences);
              final grants = {...?current.installed[id]?.grants};
              value == true
                  ? grants.add(permission)
                  : grants.remove(permission);
              workspace.save(
                current.configure(id, enabled: plugin.enabled, grants: grants),
              );
            },
          ),
        for (final contribution in manifest.contributions)
          if (available(contribution.capability))
            switch (contribution.capability) {
              PluginCapability.theme => ListTile(
                title: Text(contribution.title),
                subtitle: Text(contribution.value),
                trailing: TextButton(
                  child: Text(context.l('配色を使う', 'Use colors')),
                  onPressed: () => workspace.save(
                    workspace.preferences.change({
                      'pluginTheme': id,
                      'accent': 'plugin',
                    }),
                  ),
                ),
              ),
              PluginCapability.taskTemplate
                  when workspace.modules.enabled(ModuleId.planning) =>
                ListTile(
                  title: Text(contribution.title),
                  trailing: TextButton(
                    child: Text(context.l('タスクを作成', 'Create task')),
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text(
                            context.l('タスクを作成しますか？', 'Create this task?'),
                          ),
                          content: Text(contribution.value),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text(context.l('キャンセル', 'Cancel')),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: Text(context.l('作成', 'Create')),
                            ),
                          ],
                        ),
                      );
                      final current = PluginCatalog(workspace.preferences);
                      if (confirmed == true &&
                          context.mounted &&
                          workspace.modules.enabled(ModuleId.planning) &&
                          current
                              .contributions(PluginCapability.taskTemplate)
                              .any(
                                (entry) =>
                                    entry.$1 == id &&
                                    entry.$2.value == contribution.value,
                              )) {
                        await workspace.save(
                          Record.create(Kind.task, {
                            'title': contribution.value,
                          }),
                        );
                      }
                    },
                  ),
                ),
              PluginCapability.studyPreset
                  when workspace.modules.enabled(ModuleId.study) =>
                ListTile(
                  title: Text(contribution.title),
                  trailing: TextButton(
                    child: Text(context.l('インポートを開く', 'Open import')),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => StudyImportView(
                          workspace,
                          material: contribution.value,
                        ),
                      ),
                    ),
                  ),
                ),
              _ => const SizedBox.shrink(),
            },
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () async {
              final remove = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(
                    context.l('拡張機能を削除しますか？', 'Remove this extension?'),
                  ),
                  content: Text(manifest.name),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(context.l('キャンセル', 'Cancel')),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(context.l('削除', 'Remove')),
                    ),
                  ],
                ),
              );
              if (remove == true && context.mounted) {
                await workspace.save(
                  PluginCatalog(workspace.preferences).uninstall(id),
                );
              }
            },
            child: Text(context.l('アンインストール', 'Uninstall')),
          ),
        ),
      ],
    );
  }
}

String _permissionName(BuildContext context, String name) => switch (name) {
  'theme' => context.l('テーマの配色を追加', 'Offer a theme accent'),
  'homeWidget' => context.l('今日画面にウィジェットを表示', 'Show a Today widget'),
  'taskTemplate' => context.l('確認付きでタスクを作成', 'Create tasks after confirmation'),
  'studyPreset' => context.l('暗記インポートの入力ひな型を追加', 'Offer a study import preset'),
  _ => context.l('集中開始時にアプリ内通知', 'Show a notice at focus start'),
};

class _InstallManifest extends StatefulWidget {
  const _InstallManifest(this.workspace);
  final Workspace workspace;

  @override
  State<_InstallManifest> createState() => _InstallManifestState();
}

class _InstallManifestState extends State<_InstallManifest> {
  final input = TextEditingController();
  String? problem;
  PluginManifest? preview;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: input,
            maxLength: pluginManifestLimit,
            minLines: 4,
            maxLines: 9,
            onChanged: (_) => setState(() {
              preview = null;
              problem = null;
            }),
            decoration: InputDecoration(
              labelText: context.l('JSON マニフェスト', 'JSON manifest'),
              errorText: problem,
            ),
          ),
          if (preview case final PluginManifest manifest) ...[
            Text(
              '${manifest.name} ${manifest.version} · ${manifest.raw['author']}',
            ),
            Text(manifest.raw['description'] as String),
            for (final permission in manifest.permissions)
              Text(_permissionName(context, permission)),
            FilledButton(
              onPressed: () async {
                try {
                  final catalog = PluginCatalog(widget.workspace.preferences);
                  final update = catalog.installed.containsKey(manifest.id);
                  if (update) {
                    final replace = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text(
                          context.l('拡張機能を更新しますか？', 'Replace this extension?'),
                        ),
                        content: Text(
                          context.l(
                            '権限をもう一度選択してください。',
                            'Choose permissions again after updating.',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(context.l('キャンセル', 'Cancel')),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: Text(context.l('更新', 'Replace')),
                          ),
                        ],
                      ),
                    );
                    if (replace != true || !mounted) return;
                  }
                  await widget.workspace.save(
                    PluginCatalog(
                      widget.workspace.preferences,
                    ).install(manifest),
                  );
                  if (context.mounted) Navigator.pop(context);
                } on FormatException catch (error) {
                  if (mounted) setState(() => problem = error.message);
                }
              },
              child: Text(context.l('権限なしで追加', 'Install with no permissions')),
            ),
          ] else
            FilledButton(
              onPressed: () {
                try {
                  final manifest = PluginManifest.parse(input.text);
                  final catalog = PluginCatalog(widget.workspace.preferences);
                  if (!manifest.compatible(catalog.version, catalog.platform)) {
                    throw const FormatException(
                      'Incompatible platform or Daymark version',
                    );
                  }
                  setState(() {
                    preview = manifest;
                    problem = null;
                  });
                } on FormatException catch (error) {
                  setState(() => problem = error.message);
                }
              },
              child: Text(context.l('内容を確認', 'Review manifest')),
            ),
        ],
      ),
    ),
  );
}
