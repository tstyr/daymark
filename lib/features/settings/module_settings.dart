import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/modules.dart';
import '../../core/workspace.dart';

class ModuleSettings extends ConsumerWidget {
  const ModuleSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final preferences = workspace.preferences;
    final pages = orderedPages(preferences, {
      ...defaultDesktopPages,
      ...defaultMorePages,
    }).where((page) => !pageOwner(page).required).toList();
    final hidden = preferences.strings('navigationHidden').toSet();
    final pinned = preferences.data.containsKey('phoneNavigation')
        ? preferences.strings('phoneNavigation').toSet()
        : defaultPhonePages
              .where(phonePageOptions.contains)
              .map((page) => page.name)
              .toSet();
    void move(int index, int destination) {
      final reordered = [...pages];
      reordered.insert(destination, reordered.removeAt(index));
      workspace.save(
        workspace.preferences.change({
          'navigationOrder': reordered.map((page) => page.name).toList(),
        }),
      );
    }

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .76,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              context.l('機能管理', 'Manage features'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final module in ModuleId.values)
              if (module != ModuleId.extensions)
                SwitchListTile(
                  title: Text(moduleName(context, module)),
                  subtitle: module.required
                      ? Text(context.l('必須機能', 'Required'))
                      : null,
                  value: workspace.modules.enabled(module),
                  onChanged: module.required
                      ? null
                      : (value) => workspace.save(
                          workspace.modules.setEnabled(module, value),
                        ),
                ),
            const Divider(),
            Text(
              context.l('ナビゲーション', 'Navigation'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final (index, page) in pages.indexed)
              ListTile(
                leading: Icon(pageIcon(page)),
                title: Text(pageTitle(context, page)),
                trailing: Wrap(
                  children: [
                    if (phonePageOptions.contains(page))
                      IconButton(
                        tooltip: pinned.contains(page.name)
                            ? context.l('下部から外す', 'Unpin from bottom bar')
                            : context.l('下部に置く', 'Pin to bottom bar'),
                        icon: Icon(
                          pinned.contains(page.name)
                              ? Icons.push_pin
                              : Icons.push_pin_outlined,
                        ),
                        onPressed:
                            pinned.contains(page.name) || pinned.length < 3
                            ? () {
                                final next = {...pinned};
                                if (!next.add(page.name))
                                  next.remove(page.name);
                                workspace.save(
                                  workspace.preferences.change({
                                    'phoneNavigation': next.toList(),
                                  }),
                                );
                              }
                            : null,
                      ),
                    IconButton(
                      tooltip: context.l('上に移動', 'Move up'),
                      icon: const Icon(Icons.keyboard_arrow_up),
                      onPressed: index == 0
                          ? null
                          : () => move(index, index - 1),
                    ),
                    IconButton(
                      tooltip: context.l('下に移動', 'Move down'),
                      icon: const Icon(Icons.keyboard_arrow_down),
                      onPressed: index + 1 == pages.length
                          ? null
                          : () => move(index, index + 1),
                    ),
                    IconButton(
                      tooltip: hidden.contains(page.name)
                          ? context.l('表示する', 'Show in navigation')
                          : context.l('非表示にする', 'Hide from navigation'),
                      icon: Icon(
                        hidden.contains(page.name)
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                      onPressed: () {
                        final next = workspace.preferences
                            .strings('navigationHidden')
                            .toSet();
                        if (!next.add(page.name)) next.remove(page.name);
                        workspace.save(
                          workspace.preferences.change({
                            'navigationHidden': next.toList(),
                          }),
                        );
                      },
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
