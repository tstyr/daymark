import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../focus/focus.dart';
import 'deck_editor.dart';
import 'import_view.dart';
import 'study_data.dart';
import 'study_plan.dart';
import 'study_session.dart';

class StudyBody extends ConsumerStatefulWidget {
  const StudyBody({super.key, this.initialDeck});
  final String? initialDeck;
  @override
  ConsumerState<StudyBody> createState() => _StudyBodyState();
}

class _StudyBodyState extends ConsumerState<StudyBody> {
  late String? current = widget.initialDeck;
  String query = '', order = 'recent';
  bool archived = false, onlyFavorites = false, selecting = false;
  final selected = <String>{};

  Workspace get workspace => ref.read(workspaceProvider);
  FocusController get focus => ref.read(focusProvider);

  Future<void> _import({Record? deck}) async {
    final result = await Navigator.of(context).push<(Record, bool)>(
      MaterialPageRoute(
        builder: (_) => StudyImportView(workspace, initialDeck: deck),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      current = result.$1.id;
      selecting = false;
      selected.clear();
      query = '';
    });
    if (result.$2) await openStudySession(context, workspace, focus, result.$1);
  }

  Future<void> _chooseDeck(
    Record source,
    List<Record> cards, {
    required bool copy,
    bool merge = false,
  }) async {
    final library = StudyLibrary(workspace);
    final destinations = library.decks
        .where((row) => row.id != source.id && !row.flag('archived'))
        .toList();
    final target = await showDialog<Record>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.l('移動先の単語帳', 'Destination deck')),
        children: [
          if (destinations.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                context.l('先に別の単語帳を作成してください', 'Create another deck first'),
              ),
            ),
          for (final row in destinations)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, row),
              child: Text(row.title),
            ),
        ],
      ),
    );
    if (!mounted || target == null) return;
    final position = library.cardsOf(target).length;
    await workspace.saveMany([
      for (final (i, item) in cards.indexed)
        (copy ? Record.create(Kind.studyCard, item.data) : item).change({
          'studyDeckId': target.id,
          'position': position + i,
        }),
      if (merge) source.change({'archived': true}),
    ]);
    if (mounted) {
      setState(() {
        if (merge) current = target.id;
        selected.clear();
        selecting = false;
      });
    }
  }

  Future<bool> _confirm(String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.l('キャンセル', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.l('実行', 'Confirm')),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _deckAction(
    String action,
    Record deck,
    StudyLibrary library,
  ) async {
    switch (action) {
      case 'edit':
        await editStudyDeck(context, workspace, deck);
      case 'favorite':
        await workspace.save(deck.change({'favorite': !deck.flag('favorite')}));
      case 'archive':
        await workspace.save(deck.change({'archived': !deck.flag('archived')}));
        if (mounted) setState(() => current = null);
      case 'duplicate':
        final duplicate = Record.create(Kind.studyDeck, {
          ...deck.data,
          'title': studyTitle(
            context.l('${deck.title} のコピー', 'Copy of ${deck.title}'),
          ),
          'archived': false,
          'progressSince': null,
        });
        await workspace.saveMany([
          duplicate,
          for (final card in library.cardsOf(deck))
            Record.create(Kind.studyCard, {
              ...card.data,
              'studyDeckId': duplicate.id,
            }),
        ]);
        if (mounted) setState(() => current = duplicate.id);
      case 'merge':
        await _chooseDeck(
          deck,
          library.cardsOf(deck),
          copy: false,
          merge: true,
        );
      case 'reset':
        final confirmed = await _confirm(
          context.l('この単語帳の習得状態をリセットしますか？', 'Reset mastery for this deck?'),
        );
        if (confirmed) {
          await workspace.save(
            deck.change({
              'progressSince': DateTime.now().toUtc().toIso8601String(),
            }),
          );
        }
      case 'delete':
        final confirmed = await _confirm(
          context.l('この単語帳とカードを削除しますか？', 'Delete this deck and its cards?'),
        );
        if (confirmed) {
          await workspace.saveMany([
            for (final row in library.cardsOf(deck))
              row.change({}, deleted: true),
            for (final row in [
              ...library.sessions,
              ...library.plans,
            ].where((row) => row.string('studyDeckId') == deck.id))
              row.change({}, deleted: true),
            deck.change({}, deleted: true),
          ]);
          if (mounted) setState(() => current = null);
        }
      case 'export':
        try {
          await exportStudyDeck(deck, library.cardsOf(deck));
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  context.l('書き出せませんでした', 'Could not export cards'),
                ),
              ),
            );
          }
        }
      case 'deadline':
        final exam = library.exam(deck);
        if (exam == null) {
          await editStudyDeck(context, workspace, deck);
          return;
        }
        final date = DateTime(exam.year, exam.month, exam.day, 23, 59);
        final deadline = Record.create(Kind.deadline, {
          'title': deck.title,
          'due': date.toUtc().toIso8601String(),
          'date': dayKey(exam),
          'studyDeckId': deck.id,
        });
        await workspace.saveMany([
          deadline,
          deck.change({'studyDeadlineId': deadline.id}),
        ]);
      case 'task':
        final goal = await _studyTaskGoal(context, deck, library);
        if (!mounted || goal == null) return;
        final task = Record.create(Kind.task, {
          'title': context.l('暗記 · ${deck.title}', 'Study · ${deck.title}'),
          'date': dayKey(DateTime.now()),
          'studyDeckId': deck.id,
          'studyGoal': goal,
          'studyProgress': 0,
          'done': false,
        });
        await workspace.save(task);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.l('学習タスクを作成しました', 'Study task created')),
            ),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspace = ref.watch(workspaceProvider);
    final library = StudyLibrary(workspace);
    final deck = current == null ? null : workspace.get(current!);
    return deck == null || deck.deleted ? _home(library) : _deck(deck, library);
  }

  Widget _home(StudyLibrary library) {
    final now = DateTime.now();
    final recent = [...library.sessions]
      ..sort((a, b) => b.string('at').compareTo(a.string('at')));
    final byDeck = {
      for (final row in recent.reversed) row.string('studyDeckId'): row,
    };
    final resume = recent
        .where(
          (row) =>
              !row.flag('finished') &&
              library.workspace.get(row.string('studyDeckId'))?.deleted ==
                  false,
        )
        .firstOrNull;
    final visible =
        library.decks
            .where(
              (row) =>
                  row.flag('archived') == archived &&
                  (!onlyFavorites || row.flag('favorite')) &&
                  [
                    row.title,
                    row.string('subject'),
                    row.string('folder'),
                    row.string('unit'),
                    ...row.strings('tags'),
                  ].join(' ').toLowerCase().contains(query.toLowerCase()),
            )
            .toList()
          ..sort(
            (a, b) => switch (order) {
              'title' => a.title.compareTo(b.title),
              'subject' => a.string('subject').compareTo(b.string('subject')),
              _ => (byDeck[b.id]?.string('at') ?? '').compareTo(
                byDeck[a.id]?.string('at') ?? '',
              ),
            },
          );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          context.l('暗記', 'Study'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 10),
        if (library.decks.any((row) => !row.flag('archived')))
          StudyOverview(
            library,
            open: (id) => setState(() {
              current = id;
              query = '';
            }),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () async {
                final created = await editStudyDeck(context, workspace);
                if (mounted && created != null) {
                  setState(() => current = created.id);
                }
              },
              icon: const Icon(Icons.add),
              label: Text(context.l('単語帳を作成', 'New deck')),
            ),
            OutlinedButton.icon(
              onPressed: _import,
              icon: const Icon(Icons.upload_file),
              label: Text(context.l('AI インポート', 'AI import')),
            ),
            if (resume != null)
              OutlinedButton(
                onPressed: () => openStudySession(
                  context,
                  workspace,
                  focus,
                  library.workspace.get(resume.string('studyDeckId'))!,
                  resume: resume,
                ),
                child: Text(
                  context.l(
                    '学習を再開 · ${resume.title}',
                    'Resume · ${resume.title}',
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          onChanged: (text) => setState(() => query = text),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: context.l(
              '単語帳・教科・タグを検索',
              'Search decks, subjects and tags',
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            FilterChip(
              label: Text(context.l('アーカイブ', 'Archived')),
              selected: archived,
              onSelected: (value) => setState(() => archived = value),
            ),
            FilterChip(
              label: Text(context.l('お気に入り', 'Favorites')),
              selected: onlyFavorites,
              onSelected: (value) => setState(() => onlyFavorites = value),
            ),
            DropdownButton<String>(
              value: order,
              onChanged: (value) => setState(() => order = value!),
              items: [
                DropdownMenuItem(
                  value: 'recent',
                  child: Text(context.l('最近の学習順', 'Recently studied')),
                ),
                DropdownMenuItem(
                  value: 'title',
                  child: Text(context.l('名前順', 'Title')),
                ),
                DropdownMenuItem(
                  value: 'subject',
                  child: Text(context.l('教科順', 'Subject')),
                ),
              ],
            ),
          ],
        ),
        for (final deck in visible)
          Builder(
            builder: (context) {
              final status = library.counts(deck, now);
              final count = library.cardsOf(deck).length;
              return Group(
                child: ListTile(
                  leading: Icon(
                    deck.flag('favorite') ? Icons.star : Icons.style_outlined,
                  ),
                  title: Text(deck.title),
                  subtitle: Text(
                    [
                      [
                        deck.string('folder'),
                        deck.string('subject'),
                        deck.string('unit'),
                        ...deck.strings('tags'),
                      ].where((v) => v.isNotEmpty).join(' · '),
                      context.l(
                        '$count 枚 · 復習 ${status.due} · 習得 ${status.mastered}',
                        '$count cards · ${status.due} due · ${status.mastered} mastered',
                      ),
                      if (byDeck[deck.id]?.time('at') case final DateTime last)
                        dayKey(last),
                    ].where((text) => text.isNotEmpty).join('\n'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => setState(() {
                    current = deck.id;
                    query = '';
                  }),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _deck(Record deck, StudyLibrary library) {
    final all = library.cardsOf(deck);
    final lower = query.toLowerCase();
    final visible = all
        .where(
          (row) => [
            row.string('front'),
            row.string('back'),
            ...row.strings('tags'),
          ].join(' ').toLowerCase().contains(lower),
        )
        .toList();
    final chosen = all.where((row) => selected.contains(row.id)).toList();
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => setState(() {
                        current = null;
                        query = '';
                        selected.clear();
                        selecting = false;
                      }),
                      tooltip: context.l('単語帳一覧', 'Deck list'),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    Expanded(
                      child: Text(
                        deck.title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    PopupMenuButton<String>(
                      onSelected: (action) =>
                          _deckAction(action, deck, library),
                      itemBuilder: (context) => [
                        for (final (key, ja, en) in const [
                          ('edit', '単語帳を編集', 'Edit deck'),
                          ('favorite', 'お気に入りを切り替え', 'Toggle favorite'),
                          ('archive', 'アーカイブを切り替え', 'Toggle archive'),
                          ('duplicate', '複製', 'Duplicate'),
                          ('merge', '別の単語帳に結合', 'Merge into another deck'),
                          ('reset', '習得状態をリセット', 'Reset progress'),
                          ('task', '学習タスクを作成', 'Create study task'),
                          ('deadline', '試験日を締切に登録', 'Add exam deadline'),
                          ('export', 'JSON を書き出す', 'Export JSON'),
                          ('delete', '削除', 'Delete'),
                        ])
                          PopupMenuItem(
                            value: key,
                            enabled:
                                key != 'task' || all.any(library.available),
                            child: Text(context.l(ja, en)),
                          ),
                      ],
                    ),
                  ],
                ),
                if (deck.string('description').isNotEmpty)
                  Text(deck.string('description')),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: () => openStudySession(
                        context,
                        workspace,
                        focus,
                        deck,
                        selected: chosen.isEmpty ? null : chosen,
                      ),
                      child: Text(
                        chosen.isEmpty
                            ? context.l('学習する', 'Study')
                            : context.l('選択したカードを学習', 'Study selected cards'),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () => showStudyPlan(context, workspace, deck),
                      child: Text(context.l('試験対策計画', 'Exam plan')),
                    ),
                    if (library.plans.any(
                      (p) => p.string('studyDeckId') == deck.id,
                    ))
                      TextButton(
                        onPressed: () => openStudySession(
                          context,
                          workspace,
                          focus,
                          deck,
                          exam: true,
                        ),
                        child: Text(context.l('短期集中で学習', 'Cram for exam')),
                      ),
                    OutlinedButton(
                      onPressed: () => editStudyCard(context, workspace, deck),
                      child: Text(context.l('カードを追加', 'Add card')),
                    ),
                    TextButton(
                      onPressed: () => _import(deck: deck),
                      child: Text(context.l('インポート', 'Import')),
                    ),
                    TextButton(
                      onPressed: () async {
                        final ids = await Navigator.of(context)
                            .push<Set<String>>(
                              MaterialPageRoute(
                                builder: (_) =>
                                    StudyCardTable(workspace, deck, all),
                              ),
                            );
                        if (mounted && ids != null) {
                          setState(() {
                            selecting = true;
                            selected.addAll(ids);
                          });
                        }
                      },
                      child: Text(context.l('一括編集', 'Bulk edit')),
                    ),
                  ],
                ),
                TextField(
                  key: ValueKey(deck.id),
                  onChanged: (text) => setState(() => query = text),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: context.l('カードを検索', 'Search cards'),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    FilterChip(
                      selected: selecting,
                      label: Text(context.l('複数選択', 'Select multiple')),
                      onSelected: (value) => setState(() {
                        selecting = value;
                        if (!value) selected.clear();
                      }),
                    ),
                    if (chosen.isNotEmpty) ...[
                      TextButton(
                        onPressed: () => _chooseDeck(deck, chosen, copy: false),
                        child: Text(context.l('移動', 'Move')),
                      ),
                      TextButton(
                        onPressed: () => _chooseDeck(deck, chosen, copy: true),
                        child: Text(context.l('コピー', 'Copy')),
                      ),
                      TextButton(
                        onPressed: () async {
                          if (!await _confirm(
                            context.l(
                              '選んだカードを削除しますか？',
                              'Delete selected cards?',
                            ),
                          )) {
                            return;
                          }
                          await workspace.saveMany(
                            chosen.map((row) => row.change({}, deleted: true)),
                          );
                          if (mounted) setState(() => selected.clear());
                        },
                        child: Text(context.l('削除', 'Delete')),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
        SliverList.builder(
          itemCount: visible.length,
          itemBuilder: (context, index) {
            final card = visible[index];
            return ListTile(
              leading: selecting
                  ? Checkbox(
                      value: selected.contains(card.id),
                      onChanged: (value) => setState(() {
                        if (value == true) {
                          selected.add(card.id);
                        } else {
                          selected.remove(card.id);
                        }
                      }),
                    )
                  : Text('${index + 1}'),
              title: Text(
                card.string('front'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  card.string('back'),
                  if (card.flag('needsReview'))
                    context.l('要確認', 'Needs review'),
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (value) async {
                  if (value == 'duplicate') {
                    await workspace.save(
                      Record.create(Kind.studyCard, {
                        ...card.data,
                        'position': all.length,
                      }),
                    );
                  } else if (value == 'delete') {
                    if (await _confirm(
                      context.l('このカードを削除しますか？', 'Delete this card?'),
                    )) {
                      await workspace.save(card.change({}, deleted: true));
                    }
                  } else {
                    await workspace.save(
                      card.change({'favorite': !card.flag('favorite')}),
                    );
                  }
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'duplicate',
                    child: Text(context.l('複製', 'Duplicate')),
                  ),
                  PopupMenuItem(
                    value: 'favorite',
                    child: Text(context.l('お気に入りを切り替え', 'Toggle favorite')),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(context.l('削除', 'Delete')),
                  ),
                ],
              ),
              onTap: () =>
                  editStudyCard(context, workspace, deck, original: card),
            );
          },
        ),
      ],
    );
  }
}

Future<int?> _studyTaskGoal(
  BuildContext context,
  Record deck,
  StudyLibrary library,
) {
  final count = library.cardsOf(deck).where(library.available).length;
  if (count == 0) return Future.value();
  final daily = library.queue(deck, 'daily', DateTime.now()).length;
  final form = GlobalKey<FormState>();
  var goal = daily.clamp(1, count);
  return showDialog<int>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.l('学習タスクを作成', 'Create study task')),
      content: Form(
        key: form,
        child: TextFormField(
          autofocus: true,
          initialValue: '$goal',
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: context.l('目標カード数', 'Target cards'),
          ),
          validator: (text) {
            final value = int.tryParse(text?.trim() ?? '');
            if (value == null || value < 1 || value > count) {
              return context.l('1〜$count 枚を入力してください', 'Enter 1–$count cards');
            }
            goal = value;
            return null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l('キャンセル', 'Cancel')),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) Navigator.pop(context, goal);
          },
          child: Text(context.l('作成', 'Create')),
        ),
      ],
    ),
  );
}

class StudyOverview extends StatelessWidget {
  const StudyOverview(
    this.library, {
    super.key,
    required this.open,
    this.focus,
  });
  final StudyLibrary library;
  final void Function(String) open;
  final FocusController? focus;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final decks = library.decks
        .where((deck) => !deck.flag('archived'))
        .toList();
    if (decks.isEmpty) return const SizedBox.shrink();
    var due = 0, fresh = 0, difficult = 0, mastered = 0, total = 0;
    final exams = <DateTime>[];
    for (final deck in decks) {
      final stats = library.counts(deck, now);
      final queue = library.queue(deck, 'daily', now);
      final selectedNew = queue
          .where((card) => library.progress(card).reviews == 0)
          .length;
      due += queue.length - selectedNew;
      fresh += selectedNew;
      difficult += stats.difficult;
      mastered += stats.mastered;
      total += library.cardsOf(deck).where(library.available).length;
      final exam = library.exam(deck);
      if (exam != null && !exam.isBefore(shiftDay(now, 0))) exams.add(exam);
    }
    exams.sort();
    final days = exams.isEmpty
        ? null
        : DateTime.utc(
            exams.first.year,
            exams.first.month,
            exams.first.day,
          ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    final next = decks.firstWhere(
      (deck) => library.queue(deck, 'daily', now).isNotEmpty,
      orElse: () => decks.first,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Group(
        child: ListTile(
          leading: const Icon(Icons.style_outlined),
          title: Text(
            context.l('復習 $due · 新規 $fresh', 'Due $due · New $fresh'),
          ),
          subtitle: Text(
            [
              context.l(
                '苦手 $difficult · 習得 $mastered/$total',
                'Difficult $difficult · Mastered $mastered/$total',
              ),
              if (days != null) context.l('試験まで $days 日', '$days days to exam'),
            ].join(' · '),
          ),
          onTap: () => open(next.id),
          trailing: TextButton(
            onPressed: () {
              final timer = focus;
              if (timer == null) {
                open(next.id);
                return;
              }
              final sessions =
                  library.sessions
                      .where(
                        (row) =>
                            row.string('studyDeckId') == next.id &&
                            !row.flag('finished'),
                      )
                      .toList()
                    ..sort((a, b) => b.string('at').compareTo(a.string('at')));
              openStudySession(
                context,
                library.workspace,
                timer,
                next,
                resume: sessions.firstOrNull,
              );
            },
            child: Text(
              focus == null
                  ? context.l('単語帳を開く', 'Open study deck')
                  : context.l('学習を始める', 'Start study'),
            ),
          ),
        ),
      ),
    );
  }
}
