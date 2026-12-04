import 'package:flutter/widgets.dart';

import '../core/record.dart';
import 'theme.dart';

List<Record> demoRecords(BuildContext context) {
  final now = DateTime.now();
  final today = dayKey(now);
  final yesterday = dayKey(shiftDay(now, -1));
  final tomorrow = dayKey(shiftDay(now, 1));
  final cards = Record.create(Kind.studyDeck, {
    'title': context.l('英単語サンプル', 'Sample vocabulary'),
    'subject': context.l('英語', 'English'),
    'exam': dayKey(shiftDay(now, 6)),
    'dailyNew': 20,
    'dailyReview': 100,
  });
  final study = Record.create(Kind.project, {
    'title': context.l('学習', 'Study'),
    'color': 0xff3569d9,
  });
  final personal = Record.create(Kind.project, {
    'title': context.l('暮らし', 'Personal'),
    'color': 0xff3f8c71,
  });
  final work = Record.create(Kind.project, {
    'title': context.l('制作', 'Studio'),
    'color': 0xff7975bd,
  });
  final read = Record.create(Kind.habit, {
    'title': context.l('本を10ページ読む', 'Read ten pages'),
    'goal': 1,
    'unit': 'count',
  });
  final plan = Record.create(Kind.habit, {
    'title': context.l('明日の予定を確認する', 'Review tomorrow’s plan'),
    'goal': 1,
    'unit': 'count',
  });
  final walk = Record.create(Kind.habit, {
    'title': context.l('20分歩く', 'Walk for twenty minutes'),
    'goal': 1,
    'unit': 'count',
  });
  String at(int day, int h, int m) => DateTime(
    now.year,
    now.month,
    now.day + day,
    h,
    m,
  ).toUtc().toIso8601String();
  Record task(
    String title,
    String day,
    Record project,
    int minutes,
    int priority,
    int order, {
    bool done = false,
  }) => Record.create(Kind.task, {
    'title': title,
    'date': day,
    'projectId': project.id,
    'estimate': minutes,
    'priority': priority,
    'position': order,
    'done': done,
    if (done) 'completedAt': at(0, 8, 30),
  });

  return [
    cards,
    for (final (i, (front, back)) in const [
      ('orbit', '軌道'),
      ('estimate', '見積もる'),
      ('observe', '観察する'),
      ('compare', '比較する'),
    ].indexed)
      Record.create(Kind.studyCard, {
        'title': front,
        'front': front,
        'back': back,
        'type': 'basic',
        'position': i,
        'studyDeckId': cards.id,
      }),
    study,
    personal,
    work,
    read,
    plan,
    walk,
    task(context.l('英単語の復習', 'Review vocabulary'), today, study, 30, 2, 0),
    task(context.l('ワイヤーフレームを確認', 'Review wireframes'), today, work, 45, 1, 1),
    task(
      context.l('図書館の本を返却', 'Return library books'),
      today,
      personal,
      15,
      0,
      2,
    ),
    task(
      context.l('週間計画を見直す', 'Review the weekly plan'),
      today,
      personal,
      15,
      0,
      3,
      done: true,
    ),
    task(
      context.l('レポートの資料を整理', 'Organize research notes'),
      yesterday,
      study,
      25,
      1,
      4,
    ),
    task(
      context.l('週末の買い物リスト', 'Make a weekend shopping list'),
      tomorrow,
      personal,
      10,
      0,
      5,
    ),
    Record.create(Kind.task, {
      'title': context.l('読みたい記事をまとめる', 'Collect articles to read'),
      'position': 6,
    }),
    Record.create(Kind.habitLog, {
      'habitId': read.id,
      'date': today,
      'value': 1,
    }),
    Record.create(Kind.event, {
      'title': context.l('チーム定例', 'Team check-in'),
      'start': at(0, 9, 30),
      'end': at(0, 10, 0),
      'projectId': work.id,
      'color': 0xff3569d9,
    }),
    Record.create(Kind.event, {
      'title': context.l('資料の読み込み', 'Read reference material'),
      'start': at(0, 13, 0),
      'end': at(0, 14, 0),
      'projectId': study.id,
      'color': 0xff7975bd,
    }),
    Record.create(Kind.event, {
      'title': context.l('図書館', 'Library'),
      'start': at(0, 16, 30),
      'end': at(0, 17, 0),
      'projectId': personal.id,
      'color': 0xff3f8c71,
    }),
    Record.create(Kind.event, {
      'title': context.l('発表リハーサル', 'Presentation rehearsal'),
      'start': at(2, 14, 0),
      'end': at(2, 15, 0),
    }),
    Record.create(Kind.deadline, {
      'title': context.l('デザイン案の提出', 'Submit the design draft'),
      'due': at(3, 18, 0),
      'projectId': work.id,
      'pinned': true,
    }),
    Record.create(Kind.deadline, {
      'title': context.l('英語の小テスト', 'English vocabulary quiz'),
      'due': at(6, 9, 0),
      'projectId': study.id,
    }),
    Record.create(Kind.note, {
      'title': context.l('週間レビュー', 'Weekly review'),
      'body': context.l(
        '## 今週できたこと\n\n- 作業時間を記録した\n- 読む本を選んだ\n\n## 来週\n\n- [ ] 学習計画を更新する',
        '## What worked this week\n\n- Tracked work time\n- Chose a book\n\n## Next week\n\n- [ ] Update the study plan',
      ),
      'pinned': true,
    }),
    Record.create(Kind.note, {
      'title': context.l('読みたい本', 'Reading list'),
      'body': context.l('- 物語の構造に関する本', '- A book about story structure'),
    }),
  ];
}
