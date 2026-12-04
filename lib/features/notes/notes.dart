import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../tasks/tasks.dart';
import '../study/deck_editor.dart';
import '../study/import_view.dart';

Future<void> editNote(
  BuildContext context,
  Workspace workspace, {
  Record? original,
}) => editor<void>(context, _NoteEditor(workspace, original));

class NotesBody extends ConsumerWidget {
  const NotesBody({super.key, this.query = ''});
  final String query;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(workspaceProvider);
    final rows =
        workspace
            .rows(Kind.note)
            .where(
              (row) =>
                  '${row.title} ${row.string('body')} ${row.strings('tags').join(' ')}'
                      .toLowerCase()
                      .contains(query.toLowerCase()),
            )
            .toList()
          ..sort(
            (a, b) => a.flag('pinned') != b.flag('pinned')
                ? (a.flag('pinned') ? -1 : 1)
                : b.string('editedAt').compareTo(a.string('editedAt')),
          );
    return Group(
      child: rows.isEmpty
          ? EmptyState(
              context.l('まだノートはありません', 'No notes yet'),
              icon: Icons.sticky_note_2_outlined,
            )
          : divided(context, [
              for (final row in rows)
                ListTile(
                  leading: Icon(
                    row.flag('pinned')
                        ? Icons.push_pin_outlined
                        : Icons.sticky_note_2_outlined,
                    color: context.colors.accent,
                  ),
                  title: Text(row.title, overflow: TextOverflow.ellipsis),
                  subtitle: row.string('body').isEmpty
                      ? null
                      : Text(
                          row
                              .string('body')
                              .split('\n')
                              .first
                              .replaceFirst(RegExp(r'^#+\s*'), ''),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                  onTap: () => editNote(context, workspace, original: row),
                  trailing: const Icon(Icons.chevron_right_rounded),
                ),
            ]),
    );
  }
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor(this.workspace, this.original);
  final Workspace workspace;
  final Record? original;
  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late Record _draft;
  late final TextEditingController title, body, tags;
  Timer? debounce;
  bool preview = false,
      pin = false,
      changed = false,
      deleted = false,
      metadata = false;
  String projectId = '', taskId = '';

  @override
  void initState() {
    super.initState();
    _draft = widget.original ?? Record.create(Kind.note, {});
    title = TextEditingController(text: _draft.title);
    body = TextEditingController(text: _draft.string('body'));
    tags = TextEditingController(text: _draft.strings('tags').join(', '));
    pin = _draft.flag('pinned');
    projectId = _draft.string('projectId');
    taskId = _draft.string('taskId');
    title.addListener(_schedule);
    body.addListener(_schedule);
    tags.addListener(_schedule);
  }

  void _schedule() {
    changed = true;
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 650), _save);
  }

  void _save() {
    debounce?.cancel();
    if (!changed || deleted || title.text.trim().isEmpty) return;
    changed = false;
    final row = _draft.change({
      'title': title.text.trim(),
      'body': body.text,
      'pinned': pin,
      'editedAt': DateTime.now().toUtc().toIso8601String(),
      'tags': tags.text
          .split(RegExp(r'[,、]'))
          .map((tag) => tag.trim())
          .where((tag) => tag.isNotEmpty)
          .take(20)
          .toSet()
          .toList(),
      'projectId': projectId.isEmpty ? null : projectId,
      'taskId': taskId.isEmpty ? null : taskId,
    });
    unawaited(widget.workspace.save(row, basedOnEditorVersion: true));
    _draft = widget.workspace.get(row.id) ?? row;
  }

  @override
  void dispose() {
    debounce?.cancel();
    title.dispose();
    body.dispose();
    tags.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final projects = widget.workspace.rows(Kind.project);
    final tasks = widget.workspace.rows(Kind.task);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _save();
      },
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: title,
                      autofocus: widget.original == null,
                      maxLength: 240,
                      decoration: InputDecoration(
                        hintText: context.l('タイトル', 'Title'),
                        counterText: '',
                        border: InputBorder.none,
                      ),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: context.l('ピン留め', 'Pin'),
                    isSelected: pin,
                    icon: const Icon(Icons.push_pin_outlined),
                    selectedIcon: Icon(
                      Icons.push_pin_rounded,
                      color: context.colors.accent,
                    ),
                    onPressed: () {
                      setState(() => pin = !pin);
                      _schedule();
                    },
                  ),
                  IconButton(
                    tooltip: context.l('詳細', 'Details'),
                    icon: const Icon(Icons.tune_rounded),
                    onPressed: () => setState(() => metadata = !metadata),
                  ),
                ],
              ),
              if (metadata) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: tags,
                  maxLength: 200,
                  decoration: InputDecoration(
                    labelText: context.l(
                      'タグ（カンマ区切り）',
                      'Tags (comma-separated)',
                    ),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: projects.any((row) => row.id == projectId)
                      ? projectId
                      : '',
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.l('プロジェクト', 'Project'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(context.l('なし', 'None')),
                    ),
                    for (final row in projects)
                      DropdownMenuItem(
                        value: row.id,
                        child: Text(row.title, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (value) {
                    setState(() => projectId = value ?? '');
                    _schedule();
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: tasks.any((row) => row.id == taskId)
                      ? taskId
                      : '',
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.l('関連タスク', 'Related task'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: '',
                      child: Text(context.l('なし', 'None')),
                    ),
                    for (final row in tasks)
                      DropdownMenuItem(
                        value: row.id,
                        child: Text(row.title, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (value) {
                    setState(() => taskId = value ?? '');
                    _schedule();
                  },
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(context.l('編集', 'Edit')),
                    selected: !preview,
                    onSelected: (_) => setState(() => preview = false),
                  ),
                  ChoiceChip(
                    label: Text(context.l('プレビュー', 'Preview')),
                    selected: preview,
                    onSelected: (_) => setState(() => preview = true),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (preview)
                Group(
                  padding: const EdgeInsets.all(14),
                  child: MarkdownText(body.text),
                )
              else
                TextField(
                  controller: body,
                  minLines: 7,
                  maxLines: 14,
                  maxLength: 24000,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  decoration: InputDecoration(
                    hintText: context.l('Markdown で入力', 'Write in Markdown'),
                    counterText: '',
                  ),
                ),
              if (body.text.trim().isNotEmpty)
                Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: () async {
                        final decks = widget.workspace.rows(Kind.studyDeck);
                        final deck = await showDialog<Record>(
                          context: context,
                          builder: (context) => SimpleDialog(
                            title: Text(context.l('カードの単語帳', 'Choose a deck')),
                            children: [
                              for (final row in decks)
                                SimpleDialogOption(
                                  onPressed: () => Navigator.pop(context, row),
                                  child: Text(row.title),
                                ),
                              SimpleDialogOption(
                                onPressed: () => Navigator.pop(
                                  context,
                                  Record.create(Kind.studyDeck, {}),
                                ),
                                child: Text(context.l('新しい単語帳', 'New deck')),
                              ),
                            ],
                          ),
                        );
                        if (!context.mounted || deck == null) return;
                        final target = deck.title.isEmpty
                            ? await editStudyDeck(context, widget.workspace)
                            : deck;
                        if (!context.mounted || target == null) return;
                        final text =
                            body.selection.isValid &&
                                !body.selection.isCollapsed
                            ? body.selection.textInside(body.text)
                            : body.text;
                        await editStudyCard(
                          context,
                          widget.workspace,
                          target,
                          front: String.fromCharCodes(text.runes.take(4000)),
                        );
                      },
                      child: Text(
                        context.l('テキストからカードを作る', 'Create card from text'),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final text =
                            body.selection.isValid &&
                                !body.selection.isCollapsed
                            ? body.selection.textInside(body.text)
                            : body.text;
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => StudyImportView(
                              widget.workspace,
                              material: text,
                            ),
                          ),
                        );
                      },
                      child: Text(
                        context.l(
                          'AI インポートの素材に使う',
                          'Use as AI import material',
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (widget.workspace.get(_draft.id) != null)
                    TextButton(
                      onPressed: () {
                        deleted = true;
                        deleteRow(context, widget.workspace, _draft);
                        Navigator.pop(context);
                      },
                      child: Text(context.l('削除', 'Delete')),
                    ),
                  FilledButton(
                    onPressed: () {
                      _save();
                      Navigator.pop(context);
                    },
                    child: Text(context.l('閉じる', 'Close')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MarkdownText extends StatelessWidget {
  const MarkdownText(this.source, {super.key});
  final String source;
  @override
  Widget build(BuildContext context) {
    final tree = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    ).parseLines(source.split('\n'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final node in tree)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _node(context, node),
          ),
      ],
    );
  }

  Widget _node(BuildContext context, md.Node node) {
    if (node is! md.Element) return Text(node.textContent);
    final size = switch (node.tag) {
      'h1' => 24.0,
      'h2' => 20.0,
      'h3' => 18.0,
      _ => 14.0,
    };
    if (node.tag == 'pre') {
      return Group(
        color: context.colors.canvas,
        padding: const EdgeInsets.all(12),
        child: SelectableText(
          node.textContent,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
        ),
      );
    }
    if (node.tag == 'ul' || node.tag == 'ol') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, child)
              in (node.children ?? const <md.Node>[]).indexed)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(node.tag == 'ol' ? '${index + 1}. ' : '• '),
                const SizedBox(width: 4),
                Expanded(child: _node(context, child)),
              ],
            ),
        ],
      );
    }
    if (node.tag == 'hr') return const Divider();
    return Text.rich(
      TextSpan(
        children: (node.children ?? const <md.Node>[])
            .map((child) => _inline(context, child))
            .toList(),
      ),
      style: TextStyle(
        fontSize: size,
        height: 1.5,
        fontWeight: node.tag.startsWith('h')
            ? FontWeight.w700
            : FontWeight.w400,
      ),
    );
  }

  InlineSpan _inline(BuildContext context, md.Node node) {
    if (node is! md.Element) return TextSpan(text: node.textContent);
    if (node.tag == 'input') {
      return TextSpan(
        text: node.attributes.containsKey('checked') ? '☑ ' : '☐ ',
      );
    }
    if (node.tag == 'a') {
      final target = Uri.tryParse(node.attributes['href'] ?? '');
      if (target?.scheme == 'https' &&
          target!.host.isNotEmpty &&
          target.userInfo.isEmpty) {
        return WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: InkWell(
            onTap: () =>
                launchUrl(target, mode: LaunchMode.externalApplication),
            child: Text(
              node.textContent,
              style: TextStyle(
                color: context.colors.accent,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        );
      }
    }
    if (node.tag == 'img') return TextSpan(text: node.attributes['alt'] ?? '');
    if (node.tag == 'br') return const TextSpan(text: '\n');
    return TextSpan(
      style: switch (node.tag) {
        'strong' => const TextStyle(fontWeight: FontWeight.w700),
        'em' => const TextStyle(fontStyle: FontStyle.italic),
        'code' => TextStyle(
          fontFamily: 'monospace',
          backgroundColor: context.colors.canvas,
        ),
        'del' => const TextStyle(decoration: TextDecoration.lineThrough),
        _ => null,
      },
      children: node.children?.map((child) => _inline(context, child)).toList(),
    );
  }
}
