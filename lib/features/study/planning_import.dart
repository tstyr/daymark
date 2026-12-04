import 'dart:convert';

import '../../core/record.dart';
import '../../core/workspace.dart';
import 'study_data.dart';
import 'study_import.dart';

class PlanningImport {
  const PlanningImport(this.rows);

  final List<Record> rows;

  Future<int> save(Workspace workspace) => workspace.addRecords(rows);
}

String _text(Map row, String field, int limit, {bool optional = false}) {
  final value = row[field];
  if (optional && value == null) return '';
  if (value is! String || value.trim().isEmpty || value.runes.length > limit) {
    throw FormatException('Invalid $field');
  }
  return value.trim();
}

String _date(Map row, String field) {
  final value = _text(row, field, 10);
  final parsed = DateTime.tryParse(value);
  if (parsed == null || dayKey(parsed) != value) {
    throw FormatException('Invalid $field date');
  }
  return value;
}

String _time(Map row, String field) {
  final value = _text(row, field, 35);
  final timestamp = DateTime.tryParse(value);
  if (timestamp == null ||
      !timestamp.isUtc ||
      !value.contains('T') ||
      dayKey(DateTime.tryParse(value.split('T').first) ?? DateTime(0)) !=
          value.split('T').first) {
    throw FormatException(
      '$field requires a date, time and explicit time zone',
    );
  }
  return timestamp.toIso8601String();
}

PlanningImport? parsePlanningImport(String text) {
  if (text.length > studyMaxBytes || utf8.encode(text).length > studyMaxBytes) {
    return null;
  }
  final source = studyPayloadSource(text);
  if (!source.startsWith('{')) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    return null;
  }
  if (decoded is! Map || decoded['format'] != 'daymark.plan') return null;
  if (decoded['version'] != 1) {
    throw const FormatException('Unsupported Daymark Plan version');
  }
  final items = decoded['records'];
  if (items is! List || items.length > 200) {
    throw const FormatException('records — expected up to 200 entries');
  }
  final rows = <String, Record>{};
  void record(Kind kind, Map<String, dynamic> data) {
    final id = studyId('daymark.plan.v1:${kind.name}:${jsonEncode(data)}');
    rows[id] = Record(id, kind, data);
  }

  for (final (index, row) in items.indexed) {
    try {
      if (row is! Map) throw const FormatException('Expected an object');
      final title = _text(row, 'title', 220);
      final details = _text(row, 'details', 4000, optional: true);
      final base = {'title': title, 'details': details};
      switch (row['type']) {
        case 'task' || 'submission':
          record(Kind.task, {
            ...base,
            if (row['date'] != null) 'date': _date(row, 'date'),
            if (row['due'] != null) 'due': _time(row, 'due'),
          });
        case 'deadline':
          record(Kind.deadline, {...base, 'due': _time(row, 'due')});
        case 'event' || 'exam' || 'lesson':
          final allDay = row['allDay'] == true;
          final start = allDay ? _date(row, 'start') : _time(row, 'start');
          final end = allDay ? _date(row, 'end') : _time(row, 'end');
          if (end.compareTo(start) < 0 || (!allDay && end == start)) {
            throw const FormatException('Event end precedes its start');
          }
          record(Kind.event, {
            ...base,
            'allDay': allDay,
            'start': start,
            'end': end,
            'repeat': 'none',
          });
        default:
          throw const FormatException('Unknown record type');
      }
    } on FormatException catch (error) {
      throw FormatException('records[${index + 1}] · ${error.message}');
    }
  }

  if (decoded['study'] case final Map study) {
    final batch = parseStudyImport(jsonEncode(study));
    final bad = batch.rows.where((row) => row.error != null).firstOrNull;
    if (bad != null) {
      throw FormatException('study.cards[${bad.number}] · ${bad.error}');
    }
    final deckId = studyId(
      'daymark.plan.deck:${jsonEncode([batch.deck, ...batch.rows.map((row) => row.fields)])}',
    );
    rows[deckId] = Record(deckId, Kind.studyDeck, {
      ...batch.deck,
      'dailyNew': 20,
      'dailyReview': 100,
    });
    final fingerprints = <String>{};
    for (final row in batch.rows) {
      final key = studyFingerprint(row.fields);
      if (!fingerprints.add(key)) continue;
      final id = studyId('$deckId:$key');
      rows[id] = Record(id, Kind.studyCard, {
        ...row.fields,
        'title': studyTitle(row.fields['front'] as String),
        'studyDeckId': deckId,
        'position': fingerprints.length - 1,
      });
    }
    if (decoded['examDate'] != null) {
      final id = studyId(
        'daymark.plan.exam:$deckId:${_date(decoded, 'examDate')}',
      );
      rows[id] = Record(id, Kind.studyPlan, {
        'title': batch.deck['title'],
        'studyDeckId': deckId,
        'exam': _date(decoded, 'examDate'),
        'minutes': 25,
        'target': fingerprints.length,
        'targetPercent': 80,
        'weakPriority': 2,
      });
    }
  } else if (decoded.containsKey('study') || decoded.containsKey('examDate')) {
    throw const FormatException(
      'An exam plan requires a Daymark Study v1 deck',
    );
  }
  if (rows.isEmpty) throw const FormatException('The plan contains no records');
  return PlanningImport(List.unmodifiable(rows.values));
}
