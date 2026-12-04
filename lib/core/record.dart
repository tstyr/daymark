import 'package:uuid/uuid.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();
const preferencesId = '5acabea6-a926-493e-a3b7-23d192016da0';

enum Kind {
  preference,
  task,
  project,
  event,
  habit,
  habitLog,
  deadline,
  note,
  timerPreset,
  ambientPreset,
  studyDeck,
  studyCard,
  studyCardState,
  studyReview,
  studySession,
  studyPlan,
}

class Record {
  const Record(
    this.id,
    this.kind,
    this.data, {
    this.version = 0,
    this.deleted = false,
  });
  Record.create(Kind kind, Map<String, dynamic> data)
    : this(newId(), kind, data);

  factory Record.fromJson(Map<String, dynamic> json) => Record(
    json['id'] as String,
    Kind.values.byName(json['kind'] as String),
    Map<String, dynamic>.from(json['payload'] as Map),
    version: json['version'] as int,
    deleted: json['deleted_at'] != null,
  );

  final String id;
  final Kind kind;
  final Map<String, dynamic> data;
  final int version;
  final bool deleted;

  String get title => string('title');
  String string(String name, [String fallback = '']) =>
      data[name] as String? ?? fallback;
  int number(String name, [int fallback = 0]) =>
      (data[name] as num?)?.toInt() ?? fallback;
  bool flag(String name) => data[name] == true;
  DateTime? time(String name) => DateTime.tryParse(string(name))?.toLocal();
  List<String> strings(String name) =>
      (data[name] as List?)?.whereType<String>().toList() ?? [];

  Record change(Map<String, dynamic> values, {int? version, bool? deleted}) =>
      Record(
        id,
        kind,
        {...data, ...values},
        version: version ?? this.version,
        deleted: deleted ?? this.deleted,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'payload': data,
    'version': version,
    'deleted_at': deleted ? 'deleted' : null,
  };
}

String dayKey(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')}';

DateTime shiftDay(DateTime day, int offset) =>
    DateTime(day.year, day.month, day.day + offset);

class QuickTask {
  const QuickTask(this.title, this.day, this.time, this.minutes);
  final String title;
  final String? day;
  final DateTime? time;
  final int? minutes;

  static QuickTask parse(String input, DateTime now) {
    var title = input.trim();
    String? day;
    DateTime? time;
    final date = RegExp(
      r'^(今日|明日|明後日|today\b|tomorrow\b)\s*',
      caseSensitive: false,
    ).firstMatch(title);
    if (date != null) {
      final offset = switch (date[1]!.toLowerCase()) {
        '明後日' => 2,
        '明日' || 'tomorrow' => 1,
        _ => 0,
      };
      final selected = shiftDay(now, offset);
      day = dayKey(selected);
      title = title.substring(date.end);
      final clock = RegExp(
        r'^(\d{1,2})(?:時(?:(\d{1,2})分)?|:(\d{2}))\s*',
      ).firstMatch(title);
      if (clock != null) {
        final hours = int.parse(clock[1]!);
        final minutes = int.parse(clock[2] ?? clock[3] ?? '0');
        if (hours < 24 && minutes < 60) {
          time = DateTime(
            selected.year,
            selected.month,
            selected.day,
            hours,
            minutes,
          );
          title = title.substring(clock.end);
        }
      }
    }
    final estimate = RegExp(
      r'(\d{1,3})\s*(分|min|m)\s*$',
      caseSensitive: false,
    ).firstMatch(title);
    final minutes = estimate == null ? null : int.parse(estimate[1]!);
    if (estimate != null) title = title.substring(0, estimate.start);
    return QuickTask(
      title.trim().isEmpty ? input.trim() : title.trim(),
      day,
      time,
      minutes,
    );
  }
}
