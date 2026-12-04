import 'package:flutter/material.dart';

import '../core/modules.dart';
import '../core/record.dart';
import 'theme.dart';

enum WorkspacePage {
  today,
  inbox,
  calendar,
  tasks,
  focus,
  habits,
  deadlines,
  notes,
  study,
  statistics,
  projects,
  settings,
  extensions,
  more,
}

String pageTitle(BuildContext context, WorkspacePage page) => switch (page) {
  WorkspacePage.today => context.l('今日', 'Today'),
  WorkspacePage.inbox => context.l('受信トレイ', 'Inbox'),
  WorkspacePage.calendar => context.l('カレンダー', 'Calendar'),
  WorkspacePage.tasks => context.l('タスク', 'Tasks'),
  WorkspacePage.focus => context.l('集中', 'Focus'),
  WorkspacePage.habits => context.l('習慣', 'Habits'),
  WorkspacePage.deadlines => context.l('締切', 'Deadlines'),
  WorkspacePage.notes => context.l('ノート', 'Notes'),
  WorkspacePage.study => context.l('暗記', 'Study'),
  WorkspacePage.statistics => context.l('統計', 'Statistics'),
  WorkspacePage.projects => context.l('プロジェクト', 'Projects'),
  WorkspacePage.settings => context.l('設定', 'Settings'),
  WorkspacePage.extensions => context.l('拡張機能', 'Extensions'),
  WorkspacePage.more => context.l('その他', 'More'),
};

IconData pageIcon(WorkspacePage page) => switch (page) {
  WorkspacePage.today => Icons.space_dashboard_outlined,
  WorkspacePage.inbox => Icons.inbox_outlined,
  WorkspacePage.calendar => Icons.calendar_today_outlined,
  WorkspacePage.tasks => Icons.check_circle_outline_rounded,
  WorkspacePage.focus => Icons.timer_outlined,
  WorkspacePage.habits => Icons.repeat_rounded,
  WorkspacePage.deadlines => Icons.flag_outlined,
  WorkspacePage.notes => Icons.sticky_note_2_outlined,
  WorkspacePage.study => Icons.style_outlined,
  WorkspacePage.statistics => Icons.bar_chart_rounded,
  WorkspacePage.projects => Icons.folder_outlined,
  WorkspacePage.settings => Icons.settings_outlined,
  WorkspacePage.extensions => Icons.extension_outlined,
  WorkspacePage.more => Icons.more_horiz_rounded,
};

const defaultPhonePages = [
  WorkspacePage.today,
  WorkspacePage.calendar,
  WorkspacePage.tasks,
  WorkspacePage.focus,
  WorkspacePage.more,
];

const phonePageOptions = [
  WorkspacePage.inbox,
  WorkspacePage.calendar,
  WorkspacePage.tasks,
  WorkspacePage.focus,
  WorkspacePage.habits,
  WorkspacePage.deadlines,
  WorkspacePage.notes,
  WorkspacePage.study,
  WorkspacePage.statistics,
  WorkspacePage.projects,
];

List<WorkspacePage> phonePages(Record preferences) {
  final stored = preferences.data.containsKey('phoneNavigation');
  final requested = stored
      ? orderedPages(preferences, phonePageOptions).where(
          (page) => preferences.strings('phoneNavigation').contains(page.name),
        )
      : defaultPhonePages.where((page) => !pageOwner(page).required);
  return [
    WorkspacePage.today,
    ...requested
        .where((page) => visibleInNavigation(preferences, page))
        .take(3),
    WorkspacePage.more,
  ];
}

enum WorkspaceLayout { phone, rail, sidebar, contextual }

WorkspaceLayout workspaceLayout(double width, {required bool android}) =>
    switch (width) {
      >= 1140 => WorkspaceLayout.contextual,
      >= 850 => WorkspaceLayout.sidebar,
      _ when width >= (android ? 720 : 660) => WorkspaceLayout.rail,
      _ => WorkspaceLayout.phone,
    };
const defaultDesktopPages = [
  WorkspacePage.today,
  WorkspacePage.inbox,
  WorkspacePage.calendar,
  WorkspacePage.tasks,
  WorkspacePage.focus,
  WorkspacePage.habits,
  WorkspacePage.deadlines,
  WorkspacePage.notes,
  WorkspacePage.study,
  WorkspacePage.statistics,
];
const defaultMorePages = [
  WorkspacePage.inbox,
  WorkspacePage.habits,
  WorkspacePage.deadlines,
  WorkspacePage.notes,
  WorkspacePage.study,
  WorkspacePage.statistics,
  WorkspacePage.projects,
  WorkspacePage.extensions,
  WorkspacePage.settings,
];

ModuleId pageOwner(WorkspacePage page) => switch (page) {
  WorkspacePage.inbox ||
  WorkspacePage.calendar ||
  WorkspacePage.tasks ||
  WorkspacePage.deadlines ||
  WorkspacePage.projects => ModuleId.planning,
  WorkspacePage.habits => ModuleId.habits,
  WorkspacePage.focus => ModuleId.focus,
  WorkspacePage.notes => ModuleId.notes,
  WorkspacePage.study => ModuleId.study,
  WorkspacePage.statistics => ModuleId.statistics,
  WorkspacePage.extensions => ModuleId.extensions,
  _ => ModuleId.core,
};

String moduleName(BuildContext context, ModuleId module) => switch (module) {
  ModuleId.core => context.l('基本機能', 'Core'),
  ModuleId.planning => context.l('予定とタスク', 'Planning'),
  ModuleId.habits => context.l('習慣', 'Habits'),
  ModuleId.focus => context.l('集中', 'Focus'),
  ModuleId.notes => context.l('ノート', 'Notes'),
  ModuleId.study => context.l('暗記', 'Study'),
  ModuleId.statistics => context.l('統計', 'Statistics'),
  ModuleId.integrations => context.l('外部連携', 'Integrations'),
  ModuleId.extensions => context.l('拡張機能', 'Extensions'),
};

bool pageEnabled(Record preferences, WorkspacePage page) =>
    ModulePreferences(preferences).enabled(pageOwner(page));

Iterable<WorkspacePage> orderedPages(
  Record preferences,
  Iterable<WorkspacePage> defaults,
) {
  final names = preferences.strings('navigationOrder');
  final available = defaults.where((page) => pageEnabled(preferences, page));
  return {
    for (final name in names) ...available.where((page) => page.name == name),
    ...available,
  };
}

bool visibleInNavigation(Record preferences, WorkspacePage page) =>
    pageEnabled(preferences, page) &&
    !preferences.strings('navigationHidden').contains(page.name);
