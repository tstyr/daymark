import 'dart:convert';

const studyFormat = 'daymark.study';
const studyVersion = 1;
const studyMaxCards = 1500;
const studyMaxBytes = 1572864;
const studyBlank = '____';
const studyTypes = ['basic', 'choice', 'cloze'];

String studyFingerprint(Map<String, dynamic> fields) => jsonEncode([
  fields['type'],
  (fields['front'] as String?)?.trim(),
  (fields['back'] as String?)?.trim(),
]);

String normalizeAnswer(
  String answer, {
  bool ignoreCase = false,
  bool ignoreWidth = false,
  bool ignoreSpace = false,
}) {
  var text = answer;
  if (ignoreWidth) {
    text = String.fromCharCodes(
      text.runes.map((rune) {
        if (rune >= 0xff01 && rune <= 0xff5e) return rune - 0xfee0;
        return rune == 0x3000 ? 32 : rune;
      }),
    );
  }
  if (ignoreCase) text = text.toLowerCase();
  if (ignoreSpace) text = text.replaceAll(RegExp(r'\s+'), '');
  return text;
}

bool judgeStudyAnswer(
  String value,
  Map<String, dynamic> card, {
  bool ignoreCase = false,
  bool ignoreWidth = false,
  bool ignoreSpace = false,
  bool allowPartial = false,
}) {
  String normalized(String text) => normalizeAnswer(
    text,
    ignoreCase: ignoreCase,
    ignoreWidth: ignoreWidth,
    ignoreSpace: ignoreSpace,
  );
  final response = normalized(value);
  return response.trim().isNotEmpty &&
      [
        if (card['back'] case final String back) back,
        ...(card['acceptedAnswers'] as List? ?? []).whereType<String>(),
      ].any((valid) {
        final answer = normalized(valid);
        return answer == response ||
            (allowPartial &&
                answer.runes.length >= 2 &&
                response.contains(answer));
      });
}

List<String> studyChoices(
  Map<String, dynamic> card,
  Iterable<String> candidates,
) {
  final explicit = (card['choices'] as List? ?? [])
      .whereType<String>()
      .toList();
  final answer = card['back'] as String?;
  if (answer == null) return [];
  bool duplicate(String a, String b) =>
      normalizeAnswer(
        a,
        ignoreCase: true,
        ignoreWidth: true,
        ignoreSpace: true,
      ) ==
      normalizeAnswer(
        b,
        ignoreCase: true,
        ignoreWidth: true,
        ignoreSpace: true,
      );
  if (explicit.length == 4) return explicit;
  final chosen = [answer];
  for (final option in candidates) {
    if (option.isEmpty ||
        judgeStudyAnswer(
          option,
          card,
          ignoreCase: true,
          ignoreWidth: true,
          ignoreSpace: true,
        ) ||
        chosen.any((value) => duplicate(value, option))) {
      continue;
    }
    chosen.add(option);
    if (chosen.length == 4) return chosen;
  }
  return [];
}

class StudyImportRow {
  const StudyImportRow(this.number, this.fields, [this.error]);
  final int number;
  final Map<String, dynamic> fields;
  final String? error;
}

class StudyImport {
  const StudyImport(this.deck, this.rows);
  final Map<String, dynamic> deck;
  final List<StudyImportRow> rows;
}

Map<String, dynamic> _object(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

String _text(
  Map<String, dynamic> item,
  String key,
  int max, {
  bool required = false,
}) {
  final value = item[key];
  if (value == null && !required) return '';
  if (value is! String) throw FormatException('$key — expected text');
  final clean = value.trim();
  if (clean.runes.length > max || (required && clean.isEmpty)) {
    throw FormatException('$key — ${required ? '1' : '0'}–$max characters');
  }
  return clean;
}

List<String> _list(Map<String, dynamic> item, String key, int max, int length) {
  final value = item[key];
  if (value == null) return [];
  if (value is! List ||
      value.length > max ||
      value.any(
        (v) =>
            v is! String || v.trim().isEmpty || v.trim().runes.length > length,
      )) {
    throw FormatException('$key — expected up to $max text entries');
  }
  return value.cast<String>().map((v) => v.trim()).toList();
}

Map<String, dynamic> normalizeStudyCard(Map<String, dynamic> raw) {
  final type = raw['type'] ?? 'basic';
  if (!studyTypes.contains(type)) {
    throw const FormatException('type — basic, choice, cloze');
  }
  final needsReview = raw['needsReview'] ?? false;
  if (needsReview is! bool) {
    throw const FormatException('needsReview — true or false');
  }
  if (raw['favorite'] != null && raw['favorite'] is! bool) {
    throw const FormatException('favorite — true or false');
  }
  var front = _text(raw, 'front', 4000, required: true);
  final back = _text(raw, 'back', 4000, required: !needsReview);
  final accepted = _list(raw, 'acceptedAnswers', 20, 4000);
  final choices = _list(raw, 'choices', 4, 4000);
  if (type == 'cloze') {
    front = front.replaceAll(RegExp(r'_{4,}'), studyBlank);
    if (!needsReview && studyBlank.allMatches(front).length != 1) {
      throw const FormatException('front — cloze requires one ____');
    }
  }
  if (type == 'choice' &&
      (!needsReview || choices.isNotEmpty) &&
      (choices.length != 4 ||
          choices
                  .map(
                    (v) => normalizeAnswer(
                      v,
                      ignoreCase: true,
                      ignoreWidth: true,
                      ignoreSpace: true,
                    ),
                  )
                  .toSet()
                  .length !=
              4 ||
          (back.isNotEmpty && choices.where((v) => v == back).length != 1) ||
          choices.any(
            (v) =>
                v != back &&
                judgeStudyAnswer(
                  v,
                  {'back': back, 'acceptedAnswers': accepted},
                  ignoreCase: true,
                  ignoreWidth: true,
                  ignoreSpace: true,
                ),
          ))) {
    throw const FormatException(
      'choices — four distinct options including exactly one correct answer',
    );
  }
  final source = _object(raw['source']);
  if (raw['source'] != null && raw['source'] is! Map) {
    throw const FormatException('source — expected object');
  }
  final page = source['page'];
  if (page != null && (page is! int || page < 1 || page > 100000)) {
    throw const FormatException(
      'source.page — expected an integer from 1 to 100000',
    );
  }
  final number = _text(source, 'number', 120);
  return {
    'type': type,
    'front': front,
    'back': back.isEmpty ? null : back,
    'explanation': _text(raw, 'explanation', 12000),
    'hint': _text(raw, 'hint', 4000),
    'acceptedAnswers': accepted,
    'tags': _list(raw, 'tags', 40, 120),
    if (choices.isNotEmpty) 'choices': choices,
    if (page != null || number.isNotEmpty)
      'source': {'page': ?page, if (number.isNotEmpty) 'number': number},
    'needsReview': needsReview,
    if (raw['favorite'] == true) 'favorite': true,
  };
}

String studyPayloadSource(String input) {
  final source = input.replaceFirst('\ufeff', '').trim();
  final fenced = RegExp(
    r'\x60{3}(?:json)?[ \t]*\r?\n([\s\S]*?)\r?\n\x60{3}',
    caseSensitive: false,
  ).firstMatch(source);
  return fenced?[1] ?? source;
}

StudyImport parseStudyImport(String input, {Map<String, int>? columns}) {
  if (input.length > studyMaxBytes ||
      utf8.encode(input).length > studyMaxBytes) {
    throw const FormatException('File exceeds 1.5 MiB');
  }
  final source = studyPayloadSource(input);
  if (source.isEmpty) throw const FormatException('Input is empty');
  final List entries;
  Map<String, dynamic> deck = {};
  var native = false;
  if (source.startsWith('{') || source.startsWith('[')) {
    final decoded = jsonDecode(source);
    if (decoded is List) {
      entries = decoded;
    } else {
      final object = _object(decoded);
      native = object.containsKey('format');
      if (native && object['format'] != studyFormat) {
        throw const FormatException('Unsupported format');
      }
      if (native && object['version'] != studyVersion) {
        throw const FormatException('Unsupported Daymark Study version');
      }
      final header = _object(object['deck']);
      deck = {
        'title': _text(header, 'title', 220, required: native),
        'subject': _text(header, 'subject', 220),
        'folder': _text(header, 'folder', 220),
        'unit': _text(header, 'unit', 220),
        'description': _text(header, 'description', 4000),
        'tags': _list(header, 'tags', 40, 120),
      };
      final cards = object['cards'] ?? object['items'];
      if (cards is! List) {
        throw const FormatException('cards — expected an array');
      }
      entries = cards;
    }
  } else {
    final table = studyTable(source);
    if (table.isEmpty) throw const FormatException('No rows found');
    final automatic = studyColumns(table.first);
    final data = automatic.isNotEmpty ? table.skip(1) : table;
    final mapping =
        columns ??
        (automatic.isNotEmpty
            ? automatic
            : {'front': 0, 'back': 1, 'explanation': 2});
    entries = [
      for (final row in data)
        {
          for (final field in mapping.entries)
            if (field.value >= 0 && field.value < row.length)
              field.key: row[field.value],
        },
    ];
  }
  if (entries.isEmpty || entries.length > studyMaxCards) {
    throw const FormatException('cards — expected 1–1500 cards');
  }

  final rows = <StudyImportRow>[];
  for (final (index, entry) in entries.indexed) {
    final data = Map<String, dynamic>.of(_object(entry));
    if (!native) {
      data['front'] ??= data['question'] ?? data['term'];
      data['back'] ??= data['answer'] ?? data['definition'];
    }
    try {
      if (native && (!data.containsKey('type') || !data.containsKey('back'))) {
        throw const FormatException('type and back are required');
      }
      rows.add(StudyImportRow(index + 1, normalizeStudyCard(data)));
    } on FormatException catch (error) {
      rows.add(
        StudyImportRow(index + 1, {
          for (final key in [
            'front',
            'back',
            'explanation',
            'hint',
            'source',
            'type',
            'choices',
            'tags',
            'acceptedAnswers',
            'needsReview',
          ])
            if (data.containsKey(key)) key: data[key],
        }, error.message),
      );
    }
  }
  return StudyImport(deck, rows);
}

Map<String, int> studyColumns(List<String> header) {
  final matches = <String, int>{};
  for (final (index, name) in header.indexed) {
    final key = switch (name.trim().toLowerCase()) {
      'front' || 'question' || 'term' || '問題' || '表' => 'front',
      'back' || 'answer' || 'definition' || '解答' || '裏' => 'back',
      'explanation' || '解説' => 'explanation',
      'hint' || 'ヒント' => 'hint',
      _ => null,
    };
    if (key != null) matches[key] = index;
  }
  return matches.containsKey('front') && matches.containsKey('back')
      ? matches
      : {};
}

List<List<String>> studyTable(String text) {
  final firstLine = text.split('\n').first;
  final separator = firstLine.contains('\t') ? '\t' : ',';
  final result = <List<String>>[];
  var row = <String>[];
  var field = StringBuffer();
  var quoted = false;
  var closedQuote = false;

  void cell() {
    row.add(field.toString());
    field = StringBuffer();
    closedQuote = false;
  }

  void line() {
    cell();
    if (row.any((value) => value.trim().isNotEmpty)) result.add(row);
    if (result.length > studyMaxCards + 1) {
      throw const FormatException('Too many rows');
    }
    row = [];
  }

  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (quoted) {
      if (char == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
          closedQuote = true;
        }
      } else {
        field.write(char);
      }
    } else if (char == separator) {
      cell();
    } else if (char == '\r' || char == '\n') {
      if (char == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      line();
    } else if (closedQuote) {
      if (char.trim().isNotEmpty) {
        throw const FormatException('Unexpected text after quoted field');
      }
    } else if (char == '"' && field.isEmpty) {
      quoted = true;
    } else {
      field.write(char);
    }
  }
  if (quoted) throw const FormatException('Unclosed quoted field');
  line();
  return result;
}
