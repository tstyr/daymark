import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config.dart';
import '../core/native_surface.dart';
import '../core/plugins.dart';
import '../core/modules.dart';
import '../core/record.dart';
import '../core/workspace.dart';
import '../design_system/components.dart';
import '../features/calendar/calendar.dart';
import '../features/extensions/extensions.dart';
import '../features/focus/focus.dart';
import '../features/focus/focus_view.dart';
import '../features/notes/notes.dart';
import '../features/planning/planning.dart';
import '../features/settings/settings.dart';
import '../features/statistics/statistics.dart';
import '../features/study/import_view.dart';
import '../features/study/study.dart';
import '../features/tasks/tasks.dart';
import '../features/today/today.dart';
import 'navigation.dart';
import 'theme.dart';

class WorkspaceShell extends ConsumerStatefulWidget {
  const WorkspaceShell({super.key, required this.logout, this.switchWorkspace});
  final Future<void> Function() logout;
  final Future<void> Function()? switchWorkspace;
  @override
  ConsumerState<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends ConsumerState<WorkspaceShell> {
  WorkspacePage page = WorkspacePage.today;
  final _history = <(WorkspacePage, String?, String?)>[];
  final _scrollPositions = PageStorageBucket();
  final _pluginEvents = PluginFocusEvents();
  late final FocusController _focus;
  bool _openedDeepLink = false;
  String? projectId, selectedTask;
  String? studyDeck;
  bool slim = false, showRight = true, localSearch = false;
  double rightWidth = 293;
  final find = TextEditingController();

  @override
  void initState() {
    super.initState();
    NativeSurface.quickAdd.addListener(_nativeQuickAdd);
    NativeSurface.openFocus.addListener(_nativeOpenFocus);
    NativeSurface.studyImport.addListener(_nativeStudyImport);
    _focus = ref.read(focusProvider);
    _focus.started.addListener(_focusPluginEvent);
  }

  void _nativeStudyImport() {
    final text = NativeSurface.studyImport.value;
    if (text == null) return;
    NativeSurface.studyImport.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final workspace = ref.read(workspaceProvider);
      if (workspace.demo || !workspace.modules.enabled(ModuleId.study)) return;
      final result = await Navigator.of(context).push<(Record, bool)>(
        MaterialPageRoute(
          builder: (_) => StudyImportView(workspace, initialSource: text),
        ),
      );
      if (mounted && result != null) {
        go(WorkspacePage.study, deck: result.$1.id);
      }
    });
  }

  void _focusPluginEvent() {
    if (!mounted || _focus.started.value == null) return;
    final workspace = ref.read(workspaceProvider);
    final messages = _pluginEvents.start(
      _focus.started.value!,
      PluginCatalog(workspace.preferences),
      DateTime.now(),
    );
    if (messages.isNotEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(messages.single)));
    }
  }

  void _nativeOpenFocus() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) go(WorkspacePage.focus);
  });

  void _nativeQuickAdd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final workspace = ref.read(workspaceProvider);
    if (workspace.modules.enabled(ModuleId.planning)) {
      unawaited(chooseTask(context, workspace));
    }
  });

  @override
  void dispose() {
    NativeSurface.quickAdd.removeListener(_nativeQuickAdd);
    NativeSurface.openFocus.removeListener(_nativeOpenFocus);
    NativeSurface.studyImport.removeListener(_nativeStudyImport);
    _focus.started.removeListener(_focusPluginEvent);
    find.dispose();
    super.dispose();
  }

  void go(
    WorkspacePage target, {
    Record? project,
    bool keepTask = false,
    String? deck,
    bool remember = true,
  }) {
    final workspace = ref.read(workspaceProvider);
    if (!pageEnabled(workspace.preferences, target)) return;
    if (target == WorkspacePage.notes) workspace.load([Kind.note]);
    if (target == WorkspacePage.focus) {
      workspace.load([Kind.timerPreset, Kind.ambientPreset]);
    }
    if (remember && page != target) {
      _history.add((page, projectId, studyDeck));
      if (_history.length > 24) _history.removeAt(0);
    }
    setState(() {
      page = target;
      projectId = project?.id;
      studyDeck = deck;
      if (!keepTask && target != WorkspacePage.calendar) selectedTask = null;
      localSearch = false;
      find.clear();
    });
  }

  void _back(Workspace workspace) {
    while (_history.isNotEmpty) {
      final (previous, project, deck) = _history.removeLast();
      if (previous != page && pageEnabled(workspace.preferences, previous)) {
        go(
          previous,
          project: project == null ? null : workspace.get(project),
          deck: deck,
          remember: false,
        );
        return;
      }
    }
    go(WorkspacePage.today, remember: false);
  }

  void _quickDestination(WorkspacePage target, Workspace workspace) {
    unawaited(HapticFeedback.selectionClick());
    if (target == WorkspacePage.calendar) {
      unawaited(editEvent(context, workspace));
    } else if (target == WorkspacePage.tasks || target == WorkspacePage.inbox) {
      unawaited(chooseTask(context, workspace));
    } else {
      go(target);
    }
  }

  Future<void> _search() => editor<void>(context, const _Search());

  void _add(Workspace workspace) {
    switch (page) {
      case WorkspacePage.calendar:
        unawaited(editEvent(context, workspace));
      case WorkspacePage.habits:
        unawaited(editPlanning(context, workspace, Kind.habit));
      case WorkspacePage.deadlines:
        unawaited(editPlanning(context, workspace, Kind.deadline));
      case WorkspacePage.notes:
        unawaited(editNote(context, workspace));
      case WorkspacePage.projects:
        unawaited(editPlanning(context, workspace, Kind.project));
      default:
        unawaited(
          chooseTask(
            context,
            workspace,
            project: projectId == null ? null : workspace.get(projectId!),
          ),
        );
    }
  }

  bool get _hasAdd =>
      page != WorkspacePage.extensions &&
      ![
        WorkspacePage.focus,
        WorkspacePage.study,
        WorkspacePage.statistics,
        WorkspacePage.settings,
        WorkspacePage.more,
      ].contains(page);

  Widget _addButton(BuildContext context, Workspace workspace) =>
      FilledButton.icon(
        onPressed: () => _add(workspace),
        icon: const Icon(Icons.add_rounded, size: 19),
        label: Text(switch (page) {
          WorkspacePage.calendar => context.l('予定を追加', 'New event'),
          WorkspacePage.habits => context.l('習慣を追加', 'New habit'),
          WorkspacePage.deadlines => context.l('締切を追加', 'New deadline'),
          WorkspacePage.notes => context.l('ノートを追加', 'New note'),
          WorkspacePage.projects => context.l('プロジェクトを追加', 'New project'),
          _ => context.l('タスクを追加', 'New task'),
        }, style: const TextStyle(fontWeight: FontWeight.w600)),
      );

  bool get _hasLocalSearch => [
    WorkspacePage.tasks,
    WorkspacePage.inbox,
    WorkspacePage.calendar,
    WorkspacePage.notes,
    WorkspacePage.habits,
    WorkspacePage.deadlines,
    WorkspacePage.projects,
  ].contains(page);

  Widget _content(Workspace workspace, bool desktop, bool contextPane) {
    final project = projectId != null ? workspace.get(projectId!) : null;
    final query = find.text;
    return switch (page) {
      WorkspacePage.today => TodayBody(
        focusPage: () => go(WorkspacePage.focus),
        tasksPage: () => go(WorkspacePage.tasks),
        habitsPage: () => go(WorkspacePage.habits),
        deadlinePage: () => go(WorkspacePage.deadlines),
        calendarPage: () => go(WorkspacePage.calendar),
        studyPage: (deck) => go(WorkspacePage.study, deck: deck),
        contextPane: contextPane,
      ),
      WorkspacePage.tasks || WorkspacePage.inbox => TasksBody(
        key: ValueKey((page, projectId)),
        project: project,
        inbox: page == WorkspacePage.inbox,
        query: query,
        selectTask: contextPane
            ? (task) => setState(() => selectedTask = task.id)
            : null,
      ),
      WorkspacePage.calendar => CalendarBody(
        query: query,
        openStudy: (deck) => go(WorkspacePage.study, deck: deck),
      ),
      WorkspacePage.focus => FocusBody(desktop: desktop),
      WorkspacePage.habits => PlanningBody(Kind.habit, query: query),
      WorkspacePage.deadlines => PlanningBody(Kind.deadline, query: query),
      WorkspacePage.notes => NotesBody(query: query),
      WorkspacePage.study => StudyBody(
        key: ValueKey(studyDeck),
        initialDeck: studyDeck,
      ),
      WorkspacePage.statistics => const StatisticsBody(),
      WorkspacePage.projects => PlanningBody(
        Kind.project,
        query: query,
        openProject: (row) => go(WorkspacePage.tasks, project: row),
      ),
      WorkspacePage.extensions => const ExtensionsBody(),
      WorkspacePage.settings => SettingsBody(
        logout: widget.logout,
        switchWorkspace: widget.switchWorkspace,
      ),
      WorkspacePage.more => Group(
        child: divided(context, [
          for (final entry in orderedPages(
            workspace.preferences,
            defaultMorePages,
          ))
            ListTile(
              leading: Icon(pageIcon(entry)),
              title: Text(pageTitle(context, entry)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => go(entry),
            ),
        ]),
      ),
    };
  }

  Widget _sidebar(Workspace workspace, bool compact) {
    final p = context.colors;
    Widget link(WorkspacePage target, {bool bottom = false}) {
      final active = target == page && projectId == null;
      final label = pageTitle(context, target);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Tooltip(
          message: compact ? label : '',
          child: Semantics(
            selected: active,
            button: true,
            child: Material(
              color: active ? p.selection : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => go(target),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 0 : 12,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisAlignment: compact
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                    children: [
                      Icon(
                        pageIcon(target),
                        size: 20,
                        color: active ? p.accent : p.muted,
                        semanticLabel: compact ? label : null,
                      ),
                      if (!compact) ...[
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: active
                                  ? p.accent
                                  : (bottom ? p.muted : p.ink),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: p.sidebar,
      child: SizedBox(
        width: compact ? 63 : 218,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 13),
          child: Column(
            children: [
              SizedBox(
                height: 67,
                child: Row(
                  mainAxisAlignment: compact
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.start,
                  children: [
                    if (!compact) const SizedBox(width: 3),
                    const BrandMark(size: 35),
                    if (!compact) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          AppConfig.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            letterSpacing: -.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: context.l('サイドバーを折りたたむ', 'Collapse sidebar'),
                        onPressed: () => setState(() => slim = true),
                        icon: Icon(
                          Icons.menu_open_rounded,
                          size: 19,
                          color: p.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (compact)
                IconButton(
                  tooltip: context.l('サイドバーを展開', 'Expand sidebar'),
                  onPressed: () => setState(() => slim = false),
                  icon: Icon(Icons.menu_rounded, size: 19, color: p.muted),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(top: 8),
                  children: [
                    for (final item in orderedPages(
                      workspace.preferences,
                      defaultDesktopPages,
                    ))
                      if (visibleInNavigation(workspace.preferences, item))
                        link(item),
                    const SizedBox(height: 9),
                    const Divider(height: 10),
                    if (visibleInNavigation(
                          workspace.preferences,
                          WorkspacePage.projects,
                        ) &&
                        compact)
                      link(WorkspacePage.projects)
                    else if (visibleInNavigation(
                      workspace.preferences,
                      WorkspacePage.projects,
                    )) ...[
                      Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              style: TextButton.styleFrom(
                                alignment: Alignment.centerLeft,
                                foregroundColor: p.muted,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                ),
                              ),
                              onPressed: () => go(WorkspacePage.projects),
                              child: Text(
                                context.l('プロジェクト', 'Projects'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: context.l('プロジェクトを追加', 'Add project'),
                            onPressed: () =>
                                editPlanning(context, workspace, Kind.project),
                            icon: Icon(
                              Icons.add_rounded,
                              size: 18,
                              color: p.muted,
                            ),
                          ),
                        ],
                      ),
                      for (final project
                          in workspace.rows(Kind.project).take(10))
                        ListTile(
                          dense: true,
                          minTileHeight: 36,
                          minLeadingWidth: 14,
                          horizontalTitleGap: 7,
                          selected: projectId == project.id,
                          selectedTileColor: p.selection,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                          ),
                          leading: Icon(
                            Icons.circle,
                            size: 8,
                            color: Color(
                              project.number('color', p.accent.toARGB32()),
                            ),
                          ),
                          title: Text(
                            project.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          onTap: () =>
                              go(WorkspacePage.tasks, project: project),
                        ),
                    ],
                  ],
                ),
              ),
              const Divider(height: 12),
              link(WorkspacePage.more, bottom: true),
              link(WorkspacePage.settings, bottom: true),
              if (!compact)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 6, 16),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: p.selection,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          switch (workspace.mode) {
                            WorkspaceMode.demo => Icons.science_outlined,
                            WorkspaceMode.local => Icons.devices_outlined,
                            WorkspaceMode.cloud => Icons.person_outline_rounded,
                          },
                          size: 17,
                          color: p.accent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          switch (workspace.mode) {
                            WorkspaceMode.demo => context.l(
                              'デモワークスペース',
                              'Demo workspace',
                            ),
                            WorkspaceMode.local => context.l(
                              'ローカルワークスペース',
                              'Local workspace',
                            ),
                            WorkspaceMode.cloud => context.l(
                              'クラウドワークスペース',
                              'Cloud workspace',
                            ),
                          },
                          maxLines: 2,
                          style: TextStyle(
                            color: p.muted,
                            fontWeight: FontWeight.w600,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorStatus(Workspace workspace) {
    final status = workspace.syncStatus;
    if (status == WorkspaceSync.clean || workspace.demo) {
      return const SizedBox.shrink();
    }
    if (workspace.local) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 13),
        child: Group(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                dense: true,
                leading: Icon(
                  Icons.storage_rounded,
                  color: context.colors.warning,
                ),
                title: Text(
                  workspace.localConflict
                      ? context.l(
                          '別のウィンドウでデータが変更されました',
                          'Data changed in another window',
                        )
                      : context.l(
                          '端末への保存に失敗しました',
                          'Could not save to this device',
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Wrap(
                  children: [
                    if (!workspace.localConflict)
                      TextButton(
                        onPressed: workspace.hasUnsavedLocalEdits
                            ? workspace.retryLocalSave
                            : workspace.refreshLocal,
                        child: Text(context.l('再試行', 'Retry')),
                      ),
                    if (workspace.hasUnsavedLocalEdits) ...[
                      TextButton(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: workspace.unsavedLocalJson),
                          );
                        },
                        child: Text(
                          context.l('未保存の変更をコピー', 'Copy unsaved edits'),
                        ),
                      ),
                      TextButton(
                        onPressed: workspace.discardUnsavedLocalEdits,
                        child: Text(
                          context.l('未保存の変更を破棄', 'Discard unsaved edits'),
                        ),
                      ),
                    ] else if (workspace.localConflict)
                      TextButton(
                        onPressed: workspace.discardUnsavedLocalEdits,
                        child: Text(context.l('閉じる', 'Dismiss')),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    final label = switch (status) {
      WorkspaceSync.storageError => context.l(
        '端末に変更を保存できません',
        'Device storage write failed',
      ),
      WorkspaceSync.conflict => context.l(
        '${workspace.conflicts.length} 件の同期競合',
        '${workspace.conflicts.length} sync conflicts',
      ),
      WorkspaceSync.offline => context.l(
        'オフライン · ${workspace.pending} 件の未送信変更',
        'Offline · ${workspace.pending} pending changes',
      ),
      WorkspaceSync.syncing => context.l(
        '${workspace.pending} 件を同期中',
        'Syncing ${workspace.pending} changes',
      ),
      WorkspaceSync.pending => context.l('未同期の変更があります', 'Changes queued'),
      WorkspaceSync.error => context.l(
        'サーバーとの同期に失敗しました',
        'Could not sync with the server',
      ),
      WorkspaceSync.clean => context.l('同期済み', 'Synced'),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Group(
        child: ListTile(
          dense: true,
          leading: Icon(Icons.sync_rounded, color: context.colors.warning),
          title: Text(label),
          trailing: TextButton(
            onPressed: status == WorkspaceSync.syncing
                ? null
                : workspace.conflicts.isEmpty
                ? workspace.sync
                : () => editor<void>(context, _Conflicts(workspace)),
            child: Text(
              workspace.conflicts.isEmpty
                  ? context.l('再試行', 'Retry')
                  : context.l('確認', 'Review'),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(workspaceProvider);
    if (kIsWeb && workspace.ready && !_openedDeepLink) {
      _openedDeepLink = true;
      final target = switch (Uri.base.queryParameters['view']) {
        'study' => WorkspacePage.study,
        'tasks' => WorkspacePage.tasks,
        'focus' => WorkspacePage.focus,
        _ => null,
      };
      if (target != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && page == WorkspacePage.today) go(target);
        });
      }
    }
    final p = context.colors;
    final dimensions = MediaQuery.sizeOf(context);
    final android = !kIsWeb && Platform.isAndroid;
    final layout = workspaceLayout(dimensions.width, android: android);
    final rail = layout != WorkspaceLayout.phone;
    final contextPane =
        layout == WorkspaceLayout.contextual &&
        showRight &&
        (workspace.modules.enabled(ModuleId.planning) ||
            workspace.modules.enabled(ModuleId.focus));
    final compact = rail && (slim || layout == WorkspaceLayout.rail);
    final desktop = rail || !android;
    final canAdd =
        _hasAdd &&
        (page != WorkspacePage.today ||
            workspace.modules.enabled(ModuleId.planning));
    final project = projectId == null ? null : workspace.get(projectId!);
    final title = project?.title ?? pageTitle(context, page);
    final date = page == WorkspacePage.today
        ? formattedDate(context, DateTime.now(), full: true)
        : null;
    final mobile = phonePages(workspace.preferences);
    final mobileIndex = mobile.contains(page)
        ? mobile.indexOf(page)
        : mobile.length - 1;
    if (!pageEnabled(workspace.preferences, page)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !pageEnabled(workspace.preferences, page)) {
          go(WorkspacePage.today);
        }
      });
    }
    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
          unawaited(_search()),
      if (workspace.modules.enabled(ModuleId.planning))
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            unawaited(chooseTask(context, workspace)),
      const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
        if (_hasLocalSearch) {
          setState(() => localSearch = true);
        } else {
          unawaited(_search());
        }
      },
      const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
          go(WorkspacePage.today),
      const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
          go(WorkspacePage.calendar),
      const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
          go(WorkspacePage.tasks),
      const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
          go(WorkspacePage.focus),
      const SingleActivator(LogicalKeyboardKey.comma, control: true): () =>
          go(WorkspacePage.settings),
    };
    Widget tools() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_hasLocalSearch)
          IconButton(
            tooltip: context.l('画面内を検索', 'Find on page'),
            onPressed: () => setState(() {
              if (localSearch) find.clear();
              localSearch = !localSearch;
            }),
            icon: Icon(
              localSearch ? Icons.close_rounded : Icons.filter_list_rounded,
              size: 19,
            ),
          ),
        IconButton(
          tooltip: context.l('横断検索', 'Search workspace'),
          onPressed: _search,
          icon: const Icon(Icons.search_rounded, size: 22),
        ),
        if (layout == WorkspaceLayout.contextual)
          IconButton(
            tooltip: context.l('右ペインを切り替え', 'Toggle right pane'),
            onPressed: () => setState(() => showRight = !showRight),
            icon: Icon(
              showRight
                  ? Icons.view_sidebar_outlined
                  : Icons.view_agenda_outlined,
              size: 19,
            ),
          ),
      ],
    );
    final content = !workspace.ready
        ? const Center(child: CircularProgressIndicator())
        : page == WorkspacePage.study
        ? Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1060),
              child: _content(workspace, desktop, contextPane),
            ),
          )
        : CustomScrollView(
            key: PageStorageKey((page, projectId, rail)),
            slivers: [
              if (rail)
                SliverToBoxAdapter(
                  child: Container(
                    height: 59,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    decoration: BoxDecoration(
                      color: p.canvas,
                      border: Border(bottom: BorderSide(color: p.line)),
                    ),
                    child: Row(
                      children: [
                        Icon(pageIcon(page), color: p.muted, size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        tools(),
                      ],
                    ),
                  ),
                )
              else
                SliverAppBar.medium(
                  backgroundColor: p.canvas,
                  surfaceTintColor: Colors.transparent,
                  foregroundColor: p.ink,
                  title: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  actions: [tools(), const SizedBox(width: 5)],
                ),
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1060),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        rail ? 30 : 16,
                        rail ? 24 : 3,
                        rail ? 30 : 16,
                        26,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (rail)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 32,
                                          height: 1.2,
                                          letterSpacing: -.8,
                                        ),
                                      ),
                                      if (date != null)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            date,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: p.muted,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (canAdd) ...[
                                  const SizedBox(width: 12),
                                  _addButton(context, workspace),
                                ],
                              ],
                            )
                          else if (date != null)
                            Text(
                              date,
                              style: TextStyle(
                                fontSize: 13,
                                color: p.muted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          if (rail || date != null) const SizedBox(height: 20),
                          if (localSearch)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 15),
                              child: TextField(
                                controller: find,
                                autofocus: true,
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  prefixIcon: const Icon(Icons.search_rounded),
                                  hintText: context.l('画面内を検索', 'Find on page'),
                                ),
                              ),
                            ),
                          _errorStatus(workspace),
                          _content(workspace, desktop, contextPane),
                          if (!rail && canAdd) const SizedBox(height: 54),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
    return CallbackShortcuts(
      bindings: shortcuts,
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: _history.isEmpty && page == WorkspacePage.today,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back(workspace);
          },
          child: Scaffold(
            body: SafeArea(
              bottom: rail,
              child: rail
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sidebar(workspace, compact),
                        VerticalDivider(width: 1, thickness: 1, color: p.line),
                        Expanded(
                          child: PageStorage(
                            bucket: _scrollPositions,
                            child: content,
                          ),
                        ),
                        if (contextPane) ...[
                          MouseRegion(
                            cursor: SystemMouseCursors.resizeColumn,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onHorizontalDragUpdate: (update) => setState(
                                () =>
                                    rightWidth = (rightWidth - update.delta.dx)
                                        .clamp(242, 382),
                              ),
                              child: SizedBox(
                                width: 6,
                                child: VerticalDivider(
                                  width: 1,
                                  thickness: 1,
                                  color: p.line,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: rightWidth,
                            child: ScheduleContext(
                              calendarPage: () =>
                                  go(WorkspacePage.calendar, keepTask: true),
                              focusPage: () => go(WorkspacePage.focus),
                              task: selectedTask == null
                                  ? null
                                  : workspace.get(selectedTask!),
                            ),
                          ),
                        ],
                      ],
                    )
                  : PageStorage(bucket: _scrollPositions, child: content),
            ),
            floatingActionButton: !rail && workspace.ready && canAdd
                ? FloatingActionButton(
                    elevation: 0,
                    focusElevation: 0,
                    hoverElevation: 0,
                    highlightElevation: 0,
                    tooltip: context.l('追加', 'Add'),
                    onPressed: () => _add(workspace),
                    backgroundColor: p.accent,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    child: const Icon(Icons.add_rounded),
                  )
                : null,
            bottomNavigationBar: rail
                ? null
                : SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (page != WorkspacePage.focus &&
                            workspace.modules.enabled(ModuleId.focus))
                          RunningBar(open: () => go(WorkspacePage.focus)),
                        NavigationBar(
                          selectedIndex: mobileIndex,
                          labelBehavior:
                              NavigationDestinationLabelBehavior.alwaysShow,
                          onDestinationSelected: (index) => go(mobile[index]),
                          destinations: [
                            for (final entry in mobile)
                              NavigationDestination(
                                icon: GestureDetector(
                                  onLongPress: () =>
                                      _quickDestination(entry, workspace),
                                  child: Icon(pageIcon(entry)),
                                ),
                                label: pageTitle(context, entry),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _Search extends ConsumerStatefulWidget {
  const _Search();
  @override
  ConsumerState<_Search> createState() => _SearchState();
}

class _SearchState extends ConsumerState<_Search> {
  String query = '';
  @override
  void initState() {
    super.initState();
    final workspace = ref.read(workspaceProvider);
    if (workspace.modules.enabled(ModuleId.notes)) workspace.load([Kind.note]);
  }

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(workspaceProvider);
    final result = [
      if (query.isNotEmpty)
        for (final kind in [
          Kind.task,
          Kind.event,
          Kind.note,
          Kind.habit,
          Kind.deadline,
          Kind.project,
        ])
          if (workspace.modules.enabled(moduleForKind(kind)))
            ...workspace
                .rows(kind)
                .where(
                  (row) =>
                      '${row.title} ${row.string('details')} ${row.string('body')} ${row.strings('tags').join(' ')}'
                          .toLowerCase()
                          .contains(query),
                )
                .take(15),
    ];
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: context.l('ワークスペースを検索', 'Search workspace'),
              ),
              onChanged: (value) =>
                  setState(() => query = value.trim().toLowerCase()),
            ),
            if (query.isNotEmpty)
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 400),
                  child: result.isEmpty
                      ? EmptyState(
                          context.l('検索結果はありません', 'No results'),
                          icon: Icons.search_off_rounded,
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          itemCount: result.length,
                          itemBuilder: (context, index) {
                            final row = result[index];
                            return ListTile(
                              leading: Icon(
                                kindIcon(row.kind),
                                color: context.colors.accent,
                              ),
                              title: Text(
                                row.title,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(kindName(context, row.kind)),
                              onTap: () => unawaited(switch (row.kind) {
                                Kind.task => chooseTask(
                                  context,
                                  workspace,
                                  task: row,
                                ),
                                Kind.event => editEvent(
                                  context,
                                  workspace,
                                  event: row,
                                ),
                                Kind.note => editNote(
                                  context,
                                  workspace,
                                  original: row,
                                ),
                                _ => editPlanning(
                                  context,
                                  workspace,
                                  row.kind,
                                  original: row,
                                ),
                              }),
                            );
                          },
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Conflicts extends ConsumerWidget {
  const _Conflicts(this.workspace);
  final Workspace workspace;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(workspaceProvider);
    final entries = workspace.conflicts.entries.toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(context.l('同期競合', 'Sync conflicts')),
          if (entries.isEmpty)
            EmptyState(context.l('すべて解決しました', 'All conflicts resolved')),
          for (final entry in entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Group(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      workspace.get(entry.key)?.title ??
                          context.l('設定', 'Preferences'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (entry.value?.title.isNotEmpty == true)
                      Text(
                        context.l(
                          'サーバー版 · ${entry.value!.title}',
                          'Server version · ${entry.value!.title}',
                        ),
                      ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () =>
                              workspace.resolve(entry.key, keepLocal: false),
                          child: Text(
                            context.l('サーバー版を使う', 'Keep server version'),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              workspace.resolve(entry.key, keepLocal: true),
                          child: Text(
                            context.l('端末の変更を適用', 'Apply local changes'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
