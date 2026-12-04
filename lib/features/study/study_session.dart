import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../../app/theme.dart';
import '../../core/record.dart';
import '../../core/workspace.dart';
import '../../design_system/components.dart';
import '../focus/focus.dart';
import '../notes/notes.dart';
import 'scheduling.dart';
import 'study_data.dart';
import 'study_import.dart';
import 'local_media.dart';

Future<void> openStudySession(
  BuildContext context,
  Workspace workspace,
  FocusController focus,
  Record deck, {
  Record? resume,
  Record? task,
  List<Record>? selected,
  bool exam = false,
}) async {
  if (resume != null) {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StudySessionView(workspace, focus, resume),
      ),
    );
    return;
  }
  final library = StudyLibrary(workspace);
  final mode = await editor<Map<String, dynamic>>(
    context,
    _SessionOptions(deck, includeAllCards: task != null),
  );
  if (mode == null || !context.mounted) return;
  final queue =
      selected ?? library.queue(deck, mode['filter'] as String, DateTime.now());
  final available = queue.where(library.available).toList();
  if (mode['mode'] == 'cloze') {
    available.removeWhere((card) => card.string('type') != 'cloze');
  }
  if (mode['random'] == true) available.shuffle();
  if (available.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.l('この条件に合うカードはありません', 'No cards match these settings'),
        ),
      ),
    );
    return;
  }
  final session = Record.create(Kind.studySession, {
    'title': deck.title,
    'studyDeckId': deck.id,
    ...mode,
    'exam': exam,
    if (task != null) 'taskId': task.id,
    'cards': available.take(studyMaxCards).map((card) => card.id).toList(),
    'cursor': 0,
    'at': DateTime.now().toUtc().toIso8601String(),
    if ((mode['timeLimit'] as int? ?? 0) > 0)
      'expiresAt': DateTime.now()
          .toUtc()
          .add(Duration(minutes: mode['timeLimit'] as int))
          .toIso8601String(),
  });
  await workspace.save(session);
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StudySessionView(workspace, focus, session),
    ),
  );
}

class _SessionOptions extends StatefulWidget {
  const _SessionOptions(this.deck, {required this.includeAllCards});
  final Record deck;
  final bool includeAllCards;
  @override
  State<_SessionOptions> createState() => _SessionOptionsState();
}

class _SessionOptionsState extends State<_SessionOptions> {
  String mode = 'flash';
  late String filter = widget.includeAllCards ? 'all' : 'daily';
  bool random = false, reverse = false, alternate = false, detailed = true;
  bool ignoreCase = false, ignoreWidth = false, ignoreSpace = false;
  bool allowPartial = false;
  int timeLimit = 0;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.deck.title, style: Theme.of(context).textTheme.titleLarge),
        DropdownButtonFormField<String>(
          initialValue: mode,
          decoration: InputDecoration(
            labelText: context.l('学習モード', 'Study mode'),
          ),
          items: [
            for (final (key, ja, en) in const [
              ('flash', 'フラッシュカード', 'Flashcards'),
              ('choice', '4択テスト', 'Multiple choice'),
              ('written', '記述式テスト', 'Written test'),
              ('cloze', '穴埋めテスト', 'Fill in the blank'),
            ])
              DropdownMenuItem(value: key, child: Text(context.l(ja, en))),
          ],
          onChanged: (value) => setState(() => mode = value!),
        ),
        DropdownButtonFormField<String>(
          initialValue: filter,
          decoration: InputDecoration(
            labelText: context.l('出題範囲', 'Card selection'),
          ),
          items: [
            for (final (key, ja, en) in const [
              ('daily', '今日の復習と新規', 'Due and new today'),
              ('all', 'すべて', 'All'),
              ('mistakes', '間違えた問題', 'Previous mistakes'),
              ('lowAccuracy', '正答率が低い問題', 'Low accuracy'),
              ('difficult', '苦手', 'Difficult'),
              ('new', '未習得', 'Unmastered'),
              ('favorite', 'お気に入り', 'Favorites'),
            ])
              DropdownMenuItem(value: key, child: Text(context.l(ja, en))),
          ],
          onChanged: (value) => setState(() => filter = value!),
        ),
        SwitchListTile(
          title: Text(context.l('ランダム順', 'Shuffle')),
          value: random,
          onChanged: (v) => setState(() => random = v),
        ),
        if (mode == 'flash') ...[
          SwitchListTile(
            title: Text(context.l('表裏を逆にする', 'Reverse sides')),
            value: reverse,
            onChanged: (v) => setState(() {
              reverse = v;
              if (v) alternate = false;
            }),
          ),
          SwitchListTile(
            title: Text(context.l('表と裏から交互に出題', 'Alternate front and back')),
            value: alternate,
            onChanged: (v) => setState(() {
              alternate = v;
              if (v) reverse = false;
            }),
          ),
          SwitchListTile(
            title: Text(context.l('4段階で評価', 'Four rating levels')),
            value: detailed,
            onChanged: (v) => setState(() => detailed = v),
          ),
        ],
        if (mode != 'flash')
          ExpansionTile(
            title: Text(context.l('表記の判定', 'Answer matching')),
            children: [
              SwitchListTile(
                title: Text(context.l('大文字・小文字を区別しない', 'Ignore letter case')),
                value: ignoreCase,
                onChanged: (v) => setState(() => ignoreCase = v),
              ),
              SwitchListTile(
                title: Text(context.l('英数字の全角・半角を区別しない', 'Ignore ASCII width')),
                value: ignoreWidth,
                onChanged: (v) => setState(() => ignoreWidth = v),
              ),
              SwitchListTile(
                title: Text(context.l('空白を区別しない', 'Ignore spaces')),
                value: ignoreSpace,
                onChanged: (v) => setState(() => ignoreSpace = v),
              ),
              if (mode == 'written' || mode == 'cloze')
                SwitchListTile(
                  title: Text(
                    context.l(
                      '解答を含む回答も正解にする',
                      'Accept responses containing an answer',
                    ),
                  ),
                  value: allowPartial,
                  onChanged: (v) => setState(() => allowPartial = v),
                ),
            ],
          ),
        DropdownButtonFormField<int>(
          initialValue: timeLimit,
          decoration: InputDecoration(
            labelText: context.l('制限時間', 'Time limit'),
          ),
          items: [
            DropdownMenuItem(
              value: 0,
              child: Text(context.l('制限なし', 'No limit')),
            ),
            for (final minutes in const [5, 10, 20, 30])
              DropdownMenuItem(
                value: minutes,
                child: Text(context.l('$minutes 分', '$minutes min')),
              ),
          ],
          onChanged: (value) => setState(() => timeLimit = value ?? 0),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, {
            'mode': mode,
            'filter': filter,
            'random': random,
            'reverse': reverse,
            'alternate': alternate,
            'detailed': detailed,
            'ignoreCase': ignoreCase,
            'ignoreWidth': ignoreWidth,
            'ignoreSpace': ignoreSpace,
            'allowPartial': allowPartial,
            'timeLimit': timeLimit,
          }),
          child: Text(context.l('学習を開始', 'Start session')),
        ),
      ],
    ),
  );
}

class StudySessionView extends StatefulWidget {
  const StudySessionView(this.workspace, this.focus, this.initial, {super.key});
  final Workspace workspace;
  final FocusController focus;
  final Record initial;
  @override
  State<StudySessionView> createState() => _StudySessionViewState();
}

class _StudySessionViewState extends State<StudySessionView> {
  final input = TextEditingController();
  final time = Stopwatch()..start();
  Timer? _countdown;
  bool shown = false, busy = false, hint = false, focused = false;
  bool? correct;
  String? focusSessionId;
  String? choice;
  double swipe = 0;

  Record get session =>
      widget.workspace.get(widget.initial.id) ?? widget.initial;
  int? get _secondsLeft => session
      .time('expiresAt')
      ?.difference(DateTime.now())
      .inSeconds
      .clamp(0, 86400);

  @override
  void initState() {
    super.initState();
    focused = widget.focus.timer?.running == true;
    focusSessionId = widget.focus.timer?.json['session_id'] as String?;
    widget.focus.addListener(_focusChanged);
    if (session.time('expiresAt') != null) {
      _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (_secondsLeft == 0 && !busy && !session.flag('finished')) {
          unawaited(
            widget.workspace.save(
              session.change({'finished': true, 'timedOut': true}),
            ),
          );
        }
        if ((_secondsLeft == 0 && !busy) || session.flag('finished')) {
          _countdown?.cancel();
        }
        setState(() {});
      });
    }
  }

  void _focusChanged() {
    focused |= widget.focus.timer?.running == true;
    focusSessionId =
        widget.focus.timer?.json['session_id'] as String? ?? focusSessionId;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _countdown?.cancel();
    widget.focus.removeListener(_focusChanged);
    input.dispose();
    super.dispose();
  }

  void _reset() {
    shown = false;
    hint = false;
    correct = null;
    choice = null;
    input.clear();
    focused = widget.focus.timer?.running == true;
    focusSessionId = widget.focus.timer?.json['session_id'] as String?;
    time
      ..reset()
      ..start();
  }

  void _check(Record card, [String? selected]) {
    if (shown || _secondsLeft == 0) return;
    setState(() {
      choice = selected;
      correct = judgeStudyAnswer(
        selected ?? input.text,
        card.data,
        ignoreCase: session.flag('ignoreCase'),
        ignoreWidth: session.flag('ignoreWidth'),
        ignoreSpace: session.flag('ignoreSpace'),
        allowPartial: selected == null && session.flag('allowPartial'),
      );
      shown = true;
    });
  }

  Future<void> _rate(Record card, StudyRating rating, {bool? override}) async {
    if (busy || _secondsLeft == 0) return;
    setState(() => busy = true);
    try {
      await StudyLibrary(widget.workspace).recordReview(
        session,
        card,
        rating,
        correct: override ?? correct,
        seconds: focused ? 0 : time.elapsed.inSeconds,
        focusSession: focused ? focusSessionId : null,
        exam: session.flag('exam'),
      );
      if (mounted) setState(_reset);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _move(int delta) async {
    if (busy) return;
    final cursor = session.number('cursor');
    final change = cursor + delta;
    if (change < 0 || change >= session.strings('cards').length) return;
    await widget.workspace.save(
      session.change({'cursor': change, 'finished': false}),
    );
    if (mounted) setState(_reset);
  }

  Future<void> _retry() async {
    final original = session;
    final wrong = original.strings('wrong').toSet().where((id) {
      final row = widget.workspace.get(id);
      return row != null && !row.deleted;
    }).toList();
    if (wrong.isEmpty) return;
    final next = Record.create(Kind.studySession, {
      ...original.data,
      'cards': wrong,
      'wrong': <String>[],
      'cursor': 0,
      'finished': false,
      'timedOut': false,
      if (original.number('timeLimit') > 0)
        'expiresAt': DateTime.now()
            .toUtc()
            .add(Duration(minutes: original.number('timeLimit')))
            .toIso8601String(),
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    await widget.workspace.save(next);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => StudySessionView(widget.workspace, widget.focus, next),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = session;
    final ids = row.strings('cards');
    final cursor = row.number('cursor');
    final card = cursor < ids.length ? widget.workspace.get(ids[cursor]) : null;
    final finished =
        row.flag('finished') || _secondsLeft == 0 || cursor >= ids.length;
    final flash = row.string('mode') == 'flash';
    final reverse =
        flash &&
        (row.flag('reverse') || (row.flag('alternate') && cursor.isOdd));
    final list = row.string('mode') == 'choice' && card != null
        ? (studyChoices(
            card.data,
            StudyLibrary(widget.workspace).cards[row.string('studyDeckId')]
                    ?.where((other) => !other.flag('needsReview'))
                    .map((other) => other.string('back')) ??
                [],
          )..shuffle(Random(card.id.hashCode)))
        : <String>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(row.title),
        actions: [
          if (_secondsLeft case final int left when !finished)
            Center(
              child: Text(
                '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}',
              ),
            ),
          PopupMenuButton<FocusMode>(
            tooltip: context.l('集中タイマー', 'Focus timer'),
            icon: const Icon(Icons.timer_outlined),
            onSelected: (mode) => widget.focus.command('start', {
              'mode': mode.name,
              'taskId': row.data['taskId'],
              'work': 1500,
              'short': 300,
              'long': 900,
              'rounds': 4,
            }),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: FocusMode.pomodoro,
                enabled: !widget.focus.active,
                child: Text(context.l('ポモドーロを開始', 'Start Pomodoro')),
              ),
              PopupMenuItem(
                value: FocusMode.stopwatch,
                enabled: !widget.focus.active,
                child: Text(context.l('ストップウォッチを開始', 'Start stopwatch')),
              ),
            ],
          ),
          if (widget.focus.active)
            IconButton(
              icon: const Icon(Icons.stop_circle_outlined),
              tooltip: context.l('計測を終了', 'End timer'),
              onPressed: () => widget.focus.command('end'),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: finished
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        context.l('学習を終了しました', 'Session complete'),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      Text(
                        context.l(
                          '${ids.length} 枚中 ${row.strings('wrong').length} 枚を復習',
                          '${ids.length} cards · ${row.strings('wrong').length} to revisit',
                        ),
                      ),
                      if (row.strings('wrong').isNotEmpty)
                        FilledButton(
                          onPressed: _retry,
                          child: Text(
                            context.l('間違えた問題をもう一度', 'Retry mistakes'),
                          ),
                        ),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(context.l('戻る', 'Back')),
                      ),
                    ],
                  )
                : card == null || card.deleted || card.flag('needsReview')
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(context.l('カードを利用できません', 'Card unavailable')),
                      if (cursor + 1 < ids.length)
                        FilledButton(
                          onPressed: () => _move(1),
                          child: Text(context.l('次へ', 'Next')),
                        ),
                    ],
                  )
                : CallbackShortcuts(
                    bindings: {
                      if (flash)
                        const SingleActivator(LogicalKeyboardKey.space): () =>
                            setState(() => shown = !shown),
                      if (flash)
                        const SingleActivator(
                          LogicalKeyboardKey.arrowLeft,
                        ): () =>
                            _move(-1),
                      if (flash)
                        const SingleActivator(
                          LogicalKeyboardKey.arrowRight,
                        ): () =>
                            _move(1),
                      if (flash && shown)
                        const SingleActivator(LogicalKeyboardKey.digit1): () =>
                            _rate(card, StudyRating.again),
                      if (flash && shown)
                        const SingleActivator(LogicalKeyboardKey.digit2): () =>
                            _rate(
                              card,
                              row.flag('detailed')
                                  ? StudyRating.hard
                                  : StudyRating.good,
                            ),
                      if (flash && shown && row.flag('detailed'))
                        const SingleActivator(LogicalKeyboardKey.digit3): () =>
                            _rate(card, StudyRating.good),
                      if (flash && shown && row.flag('detailed'))
                        const SingleActivator(LogicalKeyboardKey.digit4): () =>
                            _rate(card, StudyRating.easy),
                    },
                    child: Focus(
                      autofocus: flash,
                      child: ListView(
                        padding: const EdgeInsets.all(20),
                        children: [
                          Row(
                            children: [
                              Text('${cursor + 1} / ${ids.length}'),
                              const SizedBox(width: 10),
                              Expanded(
                                child: LinearProgressIndicator(
                                  value: (cursor + 1) / ids.length,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          GestureDetector(
                            onTap: flash
                                ? () => setState(() => shown = !shown)
                                : null,
                            onHorizontalDragStart: (_) => swipe = 0,
                            onHorizontalDragUpdate: (event) =>
                                swipe += event.delta.dx,
                            onHorizontalDragEnd: (_) {
                              if (swipe.abs() > 60) _move(swipe < 0 ? 1 : -1);
                            },
                            child: Group(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  StudyText(
                                    reverse
                                        ? card.string('back')
                                        : card.string('front'),
                                  ),
                                  if (!widget.workspace.demo)
                                    StudyMedia(
                                      widget.workspace,
                                      card.id,
                                      key: ValueKey(card.id),
                                    ),
                                  if (shown) ...[
                                    const Divider(height: 32),
                                    StudyText(
                                      reverse
                                          ? card.string('front')
                                          : card.string('type') == 'cloze'
                                          ? card
                                                .string('front')
                                                .replaceFirst(
                                                  studyBlank,
                                                  card.string('back'),
                                                )
                                          : card.string('back'),
                                    ),
                                    if (card
                                        .string('explanation')
                                        .isNotEmpty) ...[
                                      const SizedBox(height: 12),
                                      StudyText(card.string('explanation')),
                                    ],
                                  ],
                                  if (flash)
                                    TextButton(
                                      onPressed: () =>
                                          setState(() => shown = !shown),
                                      child: Text(
                                        shown
                                            ? context.l('表に戻す', 'Show question')
                                            : context.l('答えを表示', 'Show answer'),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if (card.string('hint').isNotEmpty && !shown)
                            hint
                                ? Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: StudyText(card.string('hint')),
                                  )
                                : TextButton(
                                    onPressed: () =>
                                        setState(() => hint = true),
                                    child: Text(context.l('ヒント', 'Hint')),
                                  ),
                          const SizedBox(height: 12),
                          if (!flash && list.isNotEmpty)
                            for (final value in list)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: OutlinedButton(
                                  onPressed: shown
                                      ? null
                                      : () => _check(card, value),
                                  child: Text(
                                    value == choice ? '● $value' : value,
                                  ),
                                ),
                              )
                          else if (!flash && !shown) ...[
                            if (row.string('mode') == 'choice')
                              Text(
                                context.l(
                                  '選択肢が足りないため記述式で出題します',
                                  'Answer in writing for this card',
                                ),
                              ),
                            TextField(
                              controller: input,
                              decoration: InputDecoration(
                                labelText: context.l('解答を入力', 'Enter answer'),
                              ),
                              onSubmitted: (_) => _check(card),
                            ),
                            TextButton(
                              onPressed: () => _check(card),
                              child: Text(context.l('採点する', 'Check answer')),
                            ),
                          ],
                          if (shown && !flash)
                            Text(
                              correct == true
                                  ? context.l('正解', 'Correct')
                                  : context.l('不正解', 'Incorrect'),
                            ),
                          if (shown)
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (flash) ...[
                                  for (final (rating, ja, en)
                                      in (row.flag('detailed')
                                          ? const [
                                              (
                                                StudyRating.again,
                                                'もう一度',
                                                'Again',
                                              ),
                                              (StudyRating.hard, '難しい', 'Hard'),
                                              (StudyRating.good, '普通', 'Good'),
                                              (StudyRating.easy, '簡単', 'Easy'),
                                            ]
                                          : const [
                                              (
                                                StudyRating.again,
                                                '覚えていない',
                                                'Not yet',
                                              ),
                                              (
                                                StudyRating.good,
                                                '覚えた',
                                                'Learned',
                                              ),
                                            ]))
                                    FilledButton(
                                      onPressed: busy
                                          ? null
                                          : () => _rate(card, rating),
                                      child: Text(context.l(ja, en)),
                                    ),
                                ] else ...[
                                  FilledButton(
                                    onPressed: busy
                                        ? null
                                        : () => _rate(
                                            card,
                                            correct == true
                                                ? StudyRating.good
                                                : StudyRating.again,
                                          ),
                                    child: Text(context.l('次へ', 'Continue')),
                                  ),
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => _rate(
                                            card,
                                            correct == true
                                                ? StudyRating.again
                                                : StudyRating.good,
                                            override: correct != true,
                                          ),
                                    child: Text(
                                      correct == true
                                          ? context.l(
                                              '不正解にする',
                                              'Mark incorrect',
                                            )
                                          : context.l('正解にする', 'Mark correct'),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              IconButton(
                                onPressed: cursor == 0 ? null : () => _move(-1),
                                tooltip: context.l('前のカード', 'Previous card'),
                                icon: const Icon(Icons.chevron_left),
                              ),
                              IconButton(
                                onPressed: cursor + 1 >= ids.length
                                    ? null
                                    : () => _move(1),
                                tooltip: context.l('次のカード', 'Next card'),
                                icon: const Icon(Icons.chevron_right),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class StudyText extends StatelessWidget {
  const StudyText(this.value, {super.key});
  final String value;

  @override
  Widget build(BuildContext context) {
    final chunks = <Widget>[];
    var start = 0;
    for (final match in RegExp(
      r'\$\$([^$]+)\$\$|\\\((.*?)\\\)|\\\[(.*?)\\\]',
      dotAll: true,
    ).allMatches(value)) {
      if (match.start > start) {
        chunks.add(MarkdownText(value.substring(start, match.start)));
      }
      final formula = match[1] ?? match[2] ?? match[3]!;
      chunks.add(
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Math.tex(
            formula,
            onErrorFallback: (_) => SelectableText(formula),
            textStyle: Theme.of(context).textTheme.titleLarge,
          ),
        ),
      );
      start = match.end;
    }
    if (start < value.length) chunks.add(MarkdownText(value.substring(start)));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: chunks,
    );
  }
}
