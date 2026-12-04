import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import '../../core/record.dart';

const classroomImportLimit = 200;

class ClassroomImportEntry {
  const ClassroomImportEntry(
    this.title,
    this.date,
    this.allDay,
    this.link,
    String source,
  ) : _source = source;

  final String title;
  final DateTime date;
  final bool allDay;
  final Uri? link;
  final String _source;

  String get id =>
      const Uuid().v5(Namespace.url.value, 'daymark:classroom-import:$_source');

  String get _day => dayKey(date.toLocal());
  String? get _due => allDay ? null : date.toUtc().toIso8601String();

  Record toTask() => Record(id, Kind.task, {
    'title': title,
    'date': _day,
    if (!allDay) 'due': _due,
    if (link != null) 'classroomImportUrl': link.toString(),
    'showClassroomDeadline': true,
  });

  Record? updateDeadline(Record existing) {
    if (existing.id != id ||
        existing.kind != Kind.task ||
        existing.deleted ||
        existing.flag('readOnly') ||
        !existing.flag('showClassroomDeadline')) {
      return null;
    }
    final oldDue = existing.time('due');
    final oldDay = oldDue == null ? existing.string('date') : dayKey(oldDue);
    final sameDeadline = allDay
        ? oldDue == null && oldDay == _day
        : oldDue?.isAtSameMomentAs(date) == true;
    if (sameDeadline) return null;

    return existing.change({
      'due': _due,
      if (allDay || existing.string('date') == oldDay) 'date': _day,
    });
  }
}

class ClassroomImportData {
  const ClassroomImportData(this.entries, this.skipped);
  final List<ClassroomImportEntry> entries;
  final int skipped;
}

final _linkPattern = RegExp(r'https://classroom\.google\.com/[^\s<>"\x27]+');
final _assignmentPath = RegExp(
  r'^/(?:u/\d+/)?c/([\w-]+)/(a|sa|mc|m)/([\w-]+)(?:/|$)',
);

Uri? classroomAssignmentUrl(String input) {
  for (final match in _linkPattern.allMatches(input)) {
    final uri = Uri.tryParse(match[0]!);
    if (uri == null || uri.host != 'classroom.google.com') continue;
    final parts = _assignmentPath.firstMatch(uri.path);
    if (parts != null) {
      return Uri.https(
        'classroom.google.com',
        '/c/${parts[1]}/${parts[2]}/${parts[3]}/details',
      );
    }
  }
  return null;
}

final _pastedDate = RegExp(
  r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:[ T](\d{1,2}):(\d{2}))?\s+',
);
final _calendarDate = RegExp(
  r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z)?)?$',
);

ClassroomImportData parsePastedClassroom(String input) {
  var skipped = 0;
  final entries = <ClassroomImportEntry>[];
  for (final raw in input.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final start = _pastedDate.firstMatch(line);
    final date = start == null ? null : _parseDate(start);
    if (start == null ||
        date == null ||
        entries.length == classroomImportLimit) {
      skipped++;
      continue;
    }
    final rest = line.substring(start.end);
    final link = classroomAssignmentUrl(rest);
    final title = rest.replaceAll(_linkPattern, '').trim();
    if (!_validTitle(title)) {
      skipped++;
      continue;
    }
    entries.add(
      ClassroomImportEntry(
        title,
        date,
        start[4] == null,
        link,
        link?.toString() ?? '$title|${date.toIso8601String()}',
      ),
    );
  }
  return ClassroomImportData(entries, skipped);
}

ClassroomImportData parseClassroomCalendar(String input) {
  final lines = input
      .replaceFirst('\uFEFF', '')
      .replaceAll(RegExp(r'\r?\n[ \t]'), '')
      .split(RegExp(r'\r?\n'));
  if (!lines.any((line) => line.trim().toUpperCase() == 'BEGIN:VCALENDAR')) {
    return const ClassroomImportData([], 1);
  }
  var skipped = 0;
  var nested = 0;
  Map<String, (String, String)>? fields;
  final entries = <ClassroomImportEntry>[];
  for (final raw in lines) {
    final line = raw.trimRight();
    final upper = line.toUpperCase();
    if (fields == null) {
      if (upper == 'BEGIN:VEVENT') fields = {};
      continue;
    }
    if (upper == 'END:VEVENT' && nested == 0) {
      final entry = _readEvent(fields);
      if (entry == null || entries.length == classroomImportLimit) {
        skipped++;
      } else {
        entries.add(entry);
      }
      fields = null;
    } else if (upper.startsWith('BEGIN:')) {
      nested++;
    } else if (upper.startsWith('END:') && nested > 0) {
      nested--;
    } else if (nested == 0) {
      final divider = line.indexOf(':');
      if (divider <= 0) continue;
      final property = line.substring(0, divider);
      fields.putIfAbsent(
        property.split(';').first.toUpperCase(),
        () => (property, line.substring(divider + 1)),
      );
    }
  }
  return ClassroomImportData(entries, skipped + (fields == null ? 0 : 1));
}

final _timezoneId = RegExp(r'(?:^|;)TZID="?([^";]+)"?', caseSensitive: false);
bool _timeZonesLoaded = false;

ClassroomImportEntry? _readEvent(Map<String, (String, String)> fields) {
  if (fields['STATUS']?.$2.toUpperCase() == 'CANCELLED' ||
      fields.containsKey('RRULE') ||
      fields.containsKey('RECURRENCE-ID')) {
    return null;
  }
  final title = _unescapeText(fields['SUMMARY']?.$2 ?? '').trim();
  if (!_validTitle(title)) return null;
  final due = fields['DUE'] ?? fields['DTSTART'];
  final start = due == null ? null : _calendarDate.firstMatch(due.$2.trim());
  if (start == null) return null;
  final zone = _timezoneId.firstMatch(due!.$1)?.group(1);
  final zoned = zone != null && start[4] != null && start[7] == null;
  final date = _parseDate(start, utc: start[7] != null || zoned);
  if (date == null) return null;
  final time = zoned ? _inTimeZone(date, zone) : date;
  if (time == null) return null;
  final link =
      classroomAssignmentUrl(_unescapeText(fields['URL']?.$2 ?? '')) ??
      classroomAssignmentUrl(_unescapeText(fields['DESCRIPTION']?.$2 ?? ''));
  final uid = fields['UID']?.$2.trim();
  final source =
      link?.toString() ??
      (uid != null && uid.isNotEmpty
          ? 'ics:$uid'
          : '$title|${time.toIso8601String()}');
  return ClassroomImportEntry(title, time, start[4] == null, link, source);
}

bool _validTitle(String title) => title.isNotEmpty && title.length <= 240;

String _unescapeText(String text) =>
    text.replaceAllMapped(RegExp(r'\\([nN,;\\])'), (match) {
      final character = match[1]!;
      return character.toLowerCase() == 'n' ? '\n' : character;
    });

DateTime? _parseDate(RegExpMatch match, {bool utc = false}) {
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  final hours = int.parse(match[4] ?? '0');
  final minutes = int.parse(match[5] ?? '0');
  final seconds = match.groupCount >= 6 ? int.parse(match[6] ?? '0') : 0;
  if (year < 1 || hours > 23 || minutes > 59 || seconds > 59) return null;
  final verified = DateTime.utc(year, month, day, hours, minutes, seconds);
  if (verified.month != month || verified.day != day) return null;
  return utc ? verified : DateTime(year, month, day, hours, minutes, seconds);
}

DateTime? _inTimeZone(DateTime date, String zone) {
  if (!_timeZonesLoaded) {
    tz_data.initializeTimeZones();
    _timeZonesLoaded = true;
  }
  try {
    return tz.TZDateTime(
      tz.getLocation(zone),
      date.year,
      date.month,
      date.day,
      date.hour,
      date.minute,
      date.second,
    ).toUtc();
  } on tz.LocationNotFoundException {
    return null;
  }
}
