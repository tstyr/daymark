import 'package:daymark/core/record.dart';
import 'package:daymark/core/workspace.dart';
import 'package:daymark/features/calendar/calendar.dart';
import 'package:daymark/features/tasks/classroom_import_data.dart';
import 'package:flutter_test/flutter_test.dart';

const classroomLink =
    'https://classroom.google.com/c/class-id/a/work-id/details';

void main() {
  test(
    'pasted assignments retain valid local deadlines and normalize links',
    () {
      final batch = parsePastedClassroom('''
2026/12/10 17:00 数学プリント https://classroom.google.com/u/2/c/class-id/a/work-id/details?authuser=2
2026-12-11 日付のみ
2026-02-30 無効な日
2026-12-12 25:00 無効な時刻
''');

      expect(batch.entries.map((entry) => entry.title), ['数学プリント', '日付のみ']);
      expect(batch.entries.first.date, DateTime(2026, 12, 10, 17));
      expect(batch.entries.first.link.toString(), classroomLink);
      expect(batch.entries.last.allDay, isTrue);
      expect(batch.entries.last.toTask().string('date'), '2026-12-11');
      expect(batch.entries.last.toTask().data.containsKey('due'), isFalse);
      expect(batch.skipped, 2);
    },
  );

  test(
    'calendar exports support IANA time zones, folded links and all-day events',
    () {
      final batch = parseClassroomCalendar(r'''
BEGIN:VCALENDAR
BEGIN:VEVENT
UID:first@calendar
DTSTART;TZID=Asia/Tokyo:20261210T170000
SUMMARY:数学\, プリント
DESCRIPTION:提出先\nhttps://classroom.google.com/c/class-id/a/
 work-id/details
BEGIN:VALARM
DESCRIPTION:あとで見る
END:VALARM
END:VEVENT
BEGIN:VEVENT
UID:date-only@calendar
DTSTART;VALUE=DATE:20261213
SUMMARY:国語
END:VEVENT
BEGIN:VEVENT
UID:regular@calendar
DTSTART:20261210T080000Z
RRULE:FREQ=WEEKLY
SUMMARY:毎週の授業
END:VEVENT
BEGIN:VEVENT
UID:cancelled@calendar
DTSTART:20261210T080000Z
STATUS:CANCELLED
SUMMARY:取り消し済み
END:VEVENT
END:VCALENDAR
''');
      expect(batch.entries.map((entry) => entry.title), ['数学, プリント', '国語']);
      expect(batch.entries.first.date, DateTime.utc(2026, 12, 10, 8));
      expect(batch.entries.first.link.toString(), classroomLink);
      expect(batch.entries.last.allDay, isTrue);
      expect(batch.skipped, 2);
    },
  );

  test('re-imports update the same task and its projected deadline', () async {
    final workspace = Workspace.demo(const []);
    addTearDown(workspace.dispose);
    final pasted = parsePastedClassroom(
      '2026-12-10 17:00 課題 $classroomLink',
    ).entries.single;
    final exported = parseClassroomCalendar('''
BEGIN:VCALENDAR
BEGIN:VEVENT
UID:classroom-work@calendar
DTSTART:20261211T080000Z
SUMMARY:別の名前になった課題
URL:$classroomLink
END:VEVENT
END:VCALENDAR
''').entries.single;
    expect(await workspace.addRecords([pasted.toTask()]), 1);
    expect(exported.id, pasted.id);
    await workspace.save(
      pasted.toTask().change({'done': true, 'details': '自分用メモ'}),
    );
    final previous = workspace.get(pasted.id)!;
    expect(pasted.updateDeadline(previous), isNull);
    final changed = exported.updateDeadline(previous)!;
    await workspace.save(changed, basedOnEditorVersion: true);
    final rows = workspace.rows(Kind.task);
    expect(rows, hasLength(1));
    expect(workspace.get(pasted.id)?.title, '課題');
    expect(workspace.get(pasted.id)?.flag('done'), isTrue);
    expect(workspace.get(pasted.id)?.string('details'), '自分用メモ');
    expect(
      classroomDeadlines(rows).single.time('start')?.toUtc(),
      DateTime.utc(2026, 12, 11, 8),
    );
    expect(exported.updateDeadline(workspace.get(pasted.id)!), isNull);
    expect(exported.updateDeadline(changed.change({}, deleted: true)), isNull);
  });

  test('an all-day update removes an old deadline time', () {
    final timed = parsePastedClassroom(
      '2026-12-10 17:00 課題 $classroomLink',
    ).entries.single;
    final allDay = parsePastedClassroom(
      '2026-12-12 課題 $classroomLink',
    ).entries.single;
    final changed = allDay.updateDeadline(timed.toTask())!;
    expect(changed.time('due'), isNull);
    expect(changed.string('date'), '2026-12-12');
    final calendar = classroomDeadlines([changed]).single;
    expect(calendar.flag('allDay'), isTrue);
    expect(calendar.string('start'), '2026-12-12');
  });
}
